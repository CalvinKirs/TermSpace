"""Compile all AppleScript branches without opening a user terminal."""
import re,subprocess,tempfile,pathlib
source=pathlib.Path("Sources/Terminal.swift").read_text()
with tempfile.TemporaryDirectory() as tmp:
    blocks=re.findall(r'try run\("""(.*?)"""',source,re.S)
    assert len(blocks)==4
    for block in blocks:
        for src,value in [(r'\(tab.window)','123'),(r'\(literal(tab.tty))','"/dev/ttys111"'),(r'\(literal(command))','"true"'),(r'\(bounds(rect))','{1,1,100,100}'),(r'\(move)','set bounds of w to {1,1,100,100}')]:
            block=block.replace(src,value)
        script='with timeout of 3 seconds\ntell application id "com.apple.Terminal"\n'+block+'\nend tell\nend timeout'
        subprocess.run(['osacompile','-o',tmp+'/test.scpt','-e',script],check=True)
    print("Four Terminal scripts compile")
