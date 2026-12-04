#!/system/bin/sh
# Fixed-line metadata is data, never sourced as shell. Paths/names are base64 encoded.
INDEX=$COLLECT_DIR/.parasite-index
# Per-package directories that captures are collected from; tests point this at a scratch tree.
SOURCE_ROOTS=${SOURCE_ROOTS:-/sdcard/Android/media /sdcard/Android/data}
# Fixed-line fields carry a one-char tag: "p:<text>" when the value is printable single-line
# ASCII (decoded by a shell builtin, no process), "b:<base64>" otherwise. Bare base64 lines
# are the legacy format and still decode; catalog_migrate rewrites them once at boot. The
# tag matters: status enumerates every capture, and a base64 process per field cost ~14s
# on a 36-capture index.
encode() {
  case "$1" in
    '') printf '' ;;
    *[![:print:]]*|' '*|*' ') printf 'b:%s' "$(printf '%s' "$1" | base64 | tr -d '\n')" ;;
    *) printf 'p:%s' "$1" ;;
  esac
}
decode() {
  case "$1" in
    '') return 0 ;;
    p:*) printf '%s' "${1#p:}" ;;
    b:*) _decode_b64 "${1#b:}" ;;
    *) _decode_b64 "$1" ;;  # legacy: untagged base64
  esac
}
_decode_b64() {
  # A here-document feeds the decoder without a printf process or a pipeline.
  base64 -d <<EOF
$1
EOF
}
capture_signature() { file_identity "$1"; }
# One-time upgrade step (service.sh runs it in the background): rewrite legacy bare-base64
# fields in the tagged format so status stops paying a decoder process per field.
catalog_migrate() {
  _cm_migrated=0
  for _cm_meta in "$INDEX"/*.meta; do
    [ -f "$_cm_meta" ] || continue
    { read -r _cm_pkg; read -r _cm_origin; read -r _cm_n; read -r _cm_p; read -r _cm_sig; read -r _cm_loc; read -r _cm_t; } < "$_cm_meta"
    _cm_legacy=0
    case "$_cm_n" in p:*|b:*) ;; *) [ -z "$_cm_n" ] || _cm_legacy=1 ;; esac
    case "$_cm_p" in p:*|b:*) ;; *) [ -z "$_cm_p" ] || _cm_legacy=1 ;; esac
    case "$_cm_t" in p:*|b:*) ;; *) [ -z "$_cm_t" ] || _cm_legacy=1 ;; esac
    [ "$_cm_legacy" = 1 ] || continue
    CID=${_cm_meta##*/}; CID=${CID%.meta}
    CPKG=$_cm_pkg; CORIGIN=$_cm_origin; CSIG=$_cm_sig; CLOCATION=$_cm_loc
    CNAME=$(decode "$_cm_n") || continue
    CPATH=$(decode "$_cm_p") || continue
    CTARGET=$(decode "$_cm_t") || continue
    catalog_write && _cm_migrated=$((_cm_migrated+1))
  done
  [ "$_cm_migrated" = 0 ] || echo "catalog: migrated $_cm_migrated entries"
  return 0
}

catalog_read() {
  case "$1" in ''|*[!a-f0-9]*) return 1 ;; esac
  [ "${#1}" = 32 ] && [ -f "$INDEX/$1.meta" ] || return 1
  CID=$1
  { read -r CPKG; read -r CORIGIN; read -r _cn; read -r _cp; read -r CSIG; read -r CLOCATION; read -r _ct; } < "$INDEX/$CID.meta"
  CPATH=$(decode "$_cp") || return 1
  [ "${2:-}" != path ] || return 0
  # Enumeration need not decode names/rename targets for missing historical files.
  # Keep the metadata itself: journal recovery and stale-ID rejection still need it.
  [ "${2:-}" != existing ] || { [ -f "$CPATH" ] && [ ! -L "$CPATH" ]; } || return 1
  CNAME=$(decode "$_cn") || return 1
  CTARGET=$(decode "$_ct") || return 1
}
catalog_write() {
  mkdir -p "$INDEX" || return 1
  { printf '%s\n' "$CPKG" "$CORIGIN" "$(encode "$CNAME")" "$(encode "$CPATH")" "$CSIG" "$CLOCATION" "$(encode "$CTARGET")"; } > "$INDEX/$CID.tmp.$$" &&
    mv -f "$INDEX/$CID.tmp.$$" "$INDEX/$CID.meta"
}
catalog_register() {
  _cr_path=$1; _cr_pkg=$2; _cr_origin=$3; _cr_location=$4
  _cr_sig=$(capture_signature "$_cr_path") || return 1
  _cr_key=$(printf '%s' "$_cr_path" | sha256sum); _cr_key=${_cr_key%% *}
  _cr_lookup=$INDEX/lookup-$_cr_key
  if [ -f "$_cr_lookup" ] && catalog_read "$(cat "$_cr_lookup")" && [ "$CPATH" = "$_cr_path" ] && [ "$CSIG" = "$_cr_sig" ]; then return 0; fi
  # A completed sync has mapped every existing metadata path under catalog.lock.
  # New notifications need no repeated full metadata scan; a damaged lookup still uses recovery.
  if [ ! -f "$INDEX/.lookup-ready" ] || [ -f "$_cr_lookup" ]; then
    for _cr_meta in "$INDEX"/*.meta; do
      [ -f "$_cr_meta" ] || continue
      _cr_id=${_cr_meta##*/}; catalog_read "${_cr_id%.meta}" || continue
      if [ "$CPATH" = "$_cr_path" ] && [ "$CSIG" = "$_cr_sig" ]; then printf '%s' "$CID" > "$_cr_lookup"; return 0; fi
    done
  fi
  CID=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
  CPKG=$_cr_pkg; CORIGIN=$_cr_origin; CNAME=$(basename "$_cr_path")
  CPATH=$_cr_path; CSIG=$_cr_sig; CLOCATION=$_cr_location; CTARGET=
  catalog_write && printf '%s' "$CID" > "$_cr_lookup"
}
catalog_progress() {
  printf '{"phase":"%s","processed":%s,"updated_at":%s}\n' "$1" "${_cs_processed:-0}" "$(date +%s)" > "$DATADIR/scan-progress.tmp.$$" && mv "$DATADIR/scan-progress.tmp.$$" "$DATADIR/scan-progress.json"
}
catalog_sync() {
  mkdir -p "$INDEX" "$DATADIR/capture-locks" || return 1
  exec 6>"$DATADIR/catalog.lock" || return 1
  lock_fd 6 || { exec 6>&-; return 1; }
  _cs_processed=0; catalog_progress journal
  # Finish a rename interrupted between the journal write and the metadata commit.
  for _cs_meta in "$INDEX"/*.meta; do
    [ -f "$_cs_meta" ] || continue
    _cs_processed=$((_cs_processed+1)); [ "$((_cs_processed%16))" != 0 ] || catalog_progress journal
    _cs_id=${_cs_meta##*/}; catalog_read "${_cs_id%.meta}" path || continue
    # Existing lookups are kept; only rebuild missing/mismatched mappings.
    _cs_key=$(printf '%s' "$CPATH" | sha256sum); _cs_key=${_cs_key%% *}
    _cs_lookup=
    { IFS= read -r _cs_lookup < "$INDEX/lookup-$_cs_key"; } 2>/dev/null || :
    [ "$_cs_lookup" = "$CID" ] || printf '%s' "$CID" > "$INDEX/lookup-$_cs_key"
    if [ "$CLOCATION" = moving ]; then
      catalog_read "$CID" || continue
      if [ -f "$CTARGET" ] && ! capture_signature "$CPATH" >/dev/null && [ "$(capture_signature "$CTARGET")" = "$CSIG" ]; then
        CPATH=$CTARGET; CTARGET=; CLOCATION=collected; catalog_write || return 1
      elif [ -f "$CPATH" ]; then CTARGET=; CLOCATION=source; catalog_write || return 1
      fi
    fi
  done
  for _cs_origin in media data; do
    catalog_progress "source-$_cs_origin"
    for _cs_dir in /sdcard/Android/$_cs_origin/*/files/RenderDoc; do
      [ -d "$_cs_dir" ] || continue
      _cs_pkg=$(printf '%s' "$_cs_dir" | sed -n 's|.*/Android/[^/]*/\([^/]*\)/files/RenderDoc$|\1|p')
      [ "$_cs_pkg" != com.rdcparasite.console ] || continue
      valid_package "$_cs_pkg" >/dev/null || continue
      for _cs_file in "$_cs_dir"/*.rdc; do
        [ -f "$_cs_file" ] && [ ! -L "$_cs_file" ] || continue
        catalog_register "$_cs_file" "$_cs_pkg" "$_cs_origin" source || return 1
        _cs_processed=$((_cs_processed+1)); [ "$((_cs_processed%16))" != 0 ] || catalog_progress "source-$_cs_origin"
      done
    done
  done
  catalog_progress collected
  for _cs_file in "$COLLECT_DIR"/*.rdc; do
    [ -f "$_cs_file" ] && [ ! -L "$_cs_file" ] || continue
    catalog_register "$_cs_file" "$(parse_capture_pkg "$(basename "$_cs_file")")" legacy collected || return 1
  done
  touch "$INDEX/.lookup-ready"
  catalog_progress done
  exec 6>&-
}
capture_resolve() {
  catalog_read "$1" || { echo '未知捕获 ID，请刷新列表' >&2; return 1; }
  [ -f "$CPATH" ] && [ "$(capture_signature "$CPATH")" = "$CSIG" ] || { echo '捕获已移动、改变或删除，请刷新列表' >&2; return 1; }
  case "$CPATH" in "$COLLECT_DIR"/*.rdc|/sdcard/Android/media/*/files/RenderDoc/*.rdc|/sdcard/Android/data/*/files/RenderDoc/*.rdc) ;; *) return 1 ;; esac
  [ ! -L "$CPATH" ] || return 1
  printf '%s\n' "$CPATH"
}
catalog_entry_json() {
  _ce_size=$(stat -c %s "$CPATH" 2>/dev/null) || return 1
  _ce_mtime=$(stat -c %Y "$CPATH" 2>/dev/null) || return 1
  case "$_ce_size:$_ce_mtime" in ''|*[!0-9:]*) return 1 ;; esac
  [ -n "$_ce_size" ] && [ -n "$_ce_mtime" ] || return 1
  printf '{"capture_id":"%s","name":"%s","storage_name":"%s","package":"%s","origin":"%s","location":"%s","path":"%s","size":%s,"mtime":%s}' \
    "$CID" "$(json_escape "$CNAME")" "$(json_escape "$(basename "$CPATH")")" "$CPKG" "$CORIGIN" "$CLOCATION" "$(json_escape "$CPATH")" \
    "$_ce_size" "$_ce_mtime"
}
# The rendered array is cached per directory-mtime key: enumerating N captures costs a stat
# and a subshell each (~14s at 415 entries), and status is called far more often than the
# catalog changes. Any add/remove/rename of captures or metas moves a directory mtime.
# Source directories are part of the key too: a capture deleted outside the module leaves its
# metadata behind on purpose, so neither the index nor the collection directory changes.
catalog_cache_key() {
  _cck_index=$(stat -c '%y' "$INDEX" 2>/dev/null)
  _cck_collect=$(stat -c '%y' "$COLLECT_DIR" 2>/dev/null)
  _cck_metas=$(ls "$INDEX"/*.meta 2>/dev/null | wc -l)
  _cck_files=$(ls "$COLLECT_DIR"/*.rdc 2>/dev/null | wc -l)
  # One line per directory; folded because the key is the first line of the cache file.
  _cck_sources=$(stat -c '%y' $SOURCE_ROOTS/*/files/RenderDoc 2>/dev/null | tr '\n' ' ')
  printf '%s|%s|%s|%s|%s' "$_cck_index" "$_cck_collect" "$_cck_metas" "$_cck_files" "$_cck_sources"
}
catalog_json() {
  _cj_cache=$DATADIR/catalog-cache.json
  _cj_key=$(catalog_cache_key)
  if [ -f "$_cj_cache" ] && [ "$(sed -n 1p "$_cj_cache" 2>/dev/null)" = "$_cj_key" ]; then
    sed -n 2p "$_cj_cache"
    return 0
  fi
  [ "${RDOC_CATALOG_READONLY:-}" = 1 ] || mkdir -p "$DATADIR" 2>/dev/null
  _cj_tmp=$_cj_cache.tmp.$$
  {
    printf '%s\n' "$_cj_key"
    _cj_sep=
    printf '['
    for _cj_meta in "$INDEX"/*.meta; do
      [ -f "$_cj_meta" ] || continue
      _cj_id=${_cj_meta##*/}; catalog_read "${_cj_id%.meta}" existing || continue
      [ "$(capture_signature "$CPATH")" = "$CSIG" ] || continue
      _cj_entry=$(catalog_entry_json) || continue
      printf '%s%s' "$_cj_sep" "$_cj_entry"
      _cj_sep=,
    done
    printf ']\n'
  } > "$_cj_tmp" 2>/dev/null
  if [ -s "$_cj_tmp" ]; then
    sed -n 2p "$_cj_tmp"
    # about promises a read-only call (its tests snapshot the tree); it sets this flag.
    [ "${RDOC_CATALOG_READONLY:-}" = 1 ] && { rm -f "$_cj_tmp"; return 0; }
    mv -f "$_cj_tmp" "$_cj_cache" 2>/dev/null || rm -f "$_cj_tmp"
  else
    rm -f "$_cj_tmp"
    printf '[]'
  fi
}
# Distinct package names the catalog has ever registered (line 1 of each meta, plaintext).
# Lock-free on purpose: catalog_write is atomic, so a concurrent writer always leaves a
# complete file behind for this reader.
catalog_packages() {
  for _cpk_meta in "$INDEX"/*.meta; do
    [ -f "$_cpk_meta" ] || continue
    head -n 1 "$_cpk_meta"
  done | sort -u
}
capture_pin() {
  mkdir -p "$DATADIR/capture-locks" || return 1
  exec 7>"$DATADIR/capture-locks/$1.lock" || return 1
  lock_fd 7 || { exec 7>&-; echo '产物正在使用，请稍后重试' >&2; return 1; }
}
