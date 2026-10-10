"""Exercise the production freezer detector with controlled kernel file contents."""
import subprocess,tempfile,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]

class FrozenTests(unittest.TestCase):
    def test_cgroup_and_wchan_freeze_detection(self):
        source=(ROOT/'module/src/rdoc_control.c').read_text(encoding='utf8')
        detector=source[source.index('static int target_frozen('):source.index('static void stop_signal(')]
        with tempfile.TemporaryDirectory() as directory:
            folder=Path(directory)
            wrapper='''#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static const char *base;
static FILE *fake_open(const char *path,const char *mode) {
 char mapped[4096]; const char *name = strstr(path,"cgroup.events")?"events":strstr(path,"wchan")?"wchan":"cgroup";
 snprintf(mapped,sizeof(mapped),"%s/%s",base,name);return fopen(mapped,mode);
}
#define fopen fake_open
'''+detector+'''\nint main(int argc,char **argv){if(argc!=2)return 2;base=argv[1];return target_frozen(42)?0:1;}\n'''
            (folder/'test.c').write_text(wrapper)
            subprocess.run(['cc','-Wall','-Wextra','-Werror',str(folder/'test.c'),'-o',str(folder/'test')],check=True)
            def detected(cgroup,events,wchan):
                for name,text in [('cgroup',cgroup),('events',events),('wchan',wchan)]: (folder/name).write_text(text)
                return subprocess.run([str(folder/'test'),str(folder)]).returncode==0
            self.assertTrue(detected('0::/uid_100/pid_42\n','populated 1\nfrozen 1\n','0'))
            self.assertFalse(detected('0::/uid_100/pid_42\n','populated 1\nfrozen 0\n','ep_poll'))
            self.assertTrue(detected('2:cpuset:/background\n','','do_freezer_trap'))
            self.assertFalse(detected('','','0'))

if __name__=='__main__':unittest.main()
