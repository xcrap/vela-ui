"""Check the Darwin ABI and the unmodified upstream Rust entry points."""
from pathlib import Path
import re
import subprocess
import sys
import tempfile

package = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(package/'compat'))
from rust import build

with tempfile.TemporaryDirectory() as folder:
    root = Path(folder).resolve()/'compat'
    crate = build(Path(sys.argv[1]).resolve(),root)
    lib = root/'lib'
    exports = subprocess.check_output(['nm','-gU',lib/'libvela_ui.dylib'],text=True)
    reference = (root/'c_abi/c_abi.blood').read_text()
    expected = set(re.findall(r'@export\("(bloodui_cabi_\w+)"\)',reference))
    assert len(expected)==24 and expected==set(re.findall(r'_(bloodui_cabi_\w+)',exports))
    subprocess.run(['clang','-Wall','-Werror','-I',lib,package/'tests/compat.c','-L',lib,'-lvela_ui',
                    '-Wl,-rpath,'+str(lib),'-o',root/'abi-test'],check=True)
    subprocess.run([root/'abi-test'],check=True)
    subprocess.run(['cargo','test','--locked'],cwd=crate,check=True)
    subprocess.run(['cargo','build','--locked','--examples'],cwd=crate,check=True)
    output = subprocess.check_output(['cargo','run','--locked','--example','counter','--','--headless'],
                                     cwd=crate,text=True)
    assert 'Count: 1' in output, output
    print(output.strip())
