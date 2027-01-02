"""Build a local copy of the pinned GPUI frontend with Vela UI as the native host."""
import argparse
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent
PIN = 'abb49de135d6be92ccf26517632d251e147f651f'


def build(source, dest):
    # Link only a throwaway or user-selected new copy. No upstream
    # source or Cargo test changes and no Blood runtime dependency.
    dest.mkdir(parents=True,exist_ok=False)
    with tempfile.TemporaryFile() as archive:
        subprocess.run(['git','-C',source,'archive',PIN,'crates/gpui-compat','c_abi/c_abi.blood'],
                       check=True,stdout=archive)
        archive.seek(0)
        subprocess.run(['tar','-xf','-'],cwd=dest,stdin=archive,check=True)
    subprocess.run([ROOT/'build.sh',dest/'lib'],check=True)
    crate = dest/'crates/gpui-compat'
    (crate/'build.rs').write_text('''fn main() {
    let dir = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../lib").canonicalize().unwrap();
    println!("cargo:rustc-link-search=native={}",dir.display());
    println!("cargo:rustc-link-lib=dylib=vela_ui");
    println!("cargo:rustc-link-arg=-Wl,-rpath,{}",dir.display());
}
''')
    return crate


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source',type=Path,help='local Mail-0/BloodUI checkout')
    parser.add_argument('dest',type=Path,help='new, private output directory')
    args = parser.parse_args()
    print(build(args.source.resolve(),args.dest.resolve()))
