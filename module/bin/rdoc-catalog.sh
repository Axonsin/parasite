#!/system/bin/sh
# Fixed-line metadata is data, never sourced as shell. Paths/names are base64 encoded.
INDEX=$COLLECT_DIR/.parasite-index
encode() { printf '%s' "$1" | base64 | tr -d '\n'; }
decode() {
  [ -n "$1" ] || return 0
  # A here-document feeds the decoder without a printf process or a pipeline.
  base64 -d <<EOF
$1
EOF
}
capture_signature() { file_identity "$1"; }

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
catalog_json() {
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
  printf ']'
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
