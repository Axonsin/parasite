"""Read release versions and canonical Android components from the actual source tree."""
from pathlib import Path
import re
ROOT=Path(__file__).resolve().parents[1]

def release_spec(root=ROOT):
    props=dict(line.split('=',1) for line in (root/'module/module.prop').read_text(encoding='utf-8').splitlines() if '=' in line)
    app=re.search(r'^version:\s*(\S+)',(root/'app/pubspec.yaml').read_text(encoding='utf-8'),re.M).group(1)
    name,code=app.split('+',1)
    api=int(re.search(r'^API_VERSION=(\d+)',(root/'module/bin/rdoc.sh').read_text(encoding='utf-8'),re.M).group(1))
    return {'module_version':props['version'],'module_version_code':int(props['versionCode']),
            'api':api,'app_version':name,'app_version_code':int(code),
            'module_zip':'parasite_'+props['version']+'.zip','activity':'com.rdcparasite.console/com.rdcparasite.console.MainActivity'}

def canonical_component(value):
    parts=value.split('/')
    if len(parts)!=2 or not all(parts): raise ValueError('Expected package/class component')
    package,name=parts
    if name.startswith('.'): name=package+name
    elif '.' not in name: name=package+'.'+name
    return package+'/'+name