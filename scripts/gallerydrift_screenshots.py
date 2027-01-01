"""Gallery Drift current-main screenshot capture, disposable emulator only."""
import argparse, hashlib, io, json, os, re, struct, subprocess, tempfile, time, unittest, zlib
import xml.etree.ElementTree as ET
from pathlib import Path
from PIL import Image, ImageDraw

BASE="b423f7b1bcb9ed13e24195b03125dd95f7be9f38"
BRANCH="refs/heads/ci/gallerydrift-screenshots-20270101"
PATHS={".github/workflows/gallerydrift-screenshots.yml","scripts/gallerydrift_screenshots.py"}
PKG="com.riccardopinato.gallerydrift"
ALBUM="GalleryDrift_Demo"
FILES=[f"GalleryDemo{i:02d}.png" for i in range(1,7)]
SHOTS=["01-gallery.png","02-folders.png","03-filename-search.png","04-photo-detail.png"]
SIZE=(1080,1920)
COLORS=[(237,35,102),(12,211,179),(242,132,29),(76,111,255),(176,233,28),(171,45,221)]
ERRORS=("Impossibile caricare la galleria. Riprova.","L’accesso alle foto è cambiato.",
        "Nessuna foto disponibile","Seleziona almeno una cartella","Operazione non riuscita",
        "Accesso alle foto negato","Preferiti temporaneamente non disponibili.",
        "Indice visivo non disponibile","Nessun risultato","Impossibile leggere tutte le foto",
        "La cartella è cambiata","Riprova")
def require(value,msg):
    if not value: raise RuntimeError(msg)
def run(*a,timeout=30,check=True):
    return subprocess.run(a,capture_output=True,timeout=timeout,check=check)
def git(*a): return run("git",*a).stdout.decode().strip()
def sha(b): return hashlib.sha256(b).hexdigest()
def norm(s): return " ".join(s.split()).casefold()
def scope():
    e=os.environ
    source=e.get("GITHUB_SHA","")
    require(e.get("GITHUB_REPOSITORY")=="riccardopinato/GalleryDrift"
            and e.get("GITHUB_EVENT_NAME")=="push" and e.get("GITHUB_REF")==BRANCH
            and re.fullmatch(r"[a-f0-9]{40}",source) and git("rev-parse","HEAD")==source,
            "exact branch/head/event required")
    require(git("rev-parse","HEAD^")==BASE and len(git("rev-list","--parents","-n","1","HEAD").split())==2,
            "exact one-parent main baseline required")
    require(set(git("diff","--name-only",BASE,source).splitlines())==PATHS,
            "additional paths forbidden")
    require(set(git("diff","--name-status",BASE,source).splitlines())=={"A\t"+p for p in PATHS},
            "only new screenshot-only files allowed")
    for path in sorted(PATHS):
        entry=git("ls-tree",source,"--",path)
        require(re.fullmatch(r"100644 blob [a-f0-9]{40}\t"+re.escape(path),entry),
                "only regular non-executable source files admitted")
def generate(i):
    # Original procedural abstract color plates, not an actual user's photos.
    # Label is embedded into each fixture image and filename; no third-party art.
    im=Image.new("RGB",(640,480),COLORS[i])
    d=ImageDraw.Draw(im)
    d.rectangle((15,15,624,464),outline=(255,255,255),width=10)
    d.ellipse((140,65,500,425),fill=COLORS[(i+2)%len(COLORS)])
    d.rectangle((18,18,190,67),fill=(0,0,0))
    d.text((34,30),f"DEMO {i+1:02d}",fill=(255,255,255))
    return im
def nodes(xml):
    result=[]
    for n in ET.fromstring(xml).iter("node"):
        if n.get("package")!=PKG or n.get("visible-to-user")=="false": continue
        coords=list(map(int,re.findall(r"-?\d+",n.get("bounds",""))))
        if len(coords)!=4: continue
        l,t,r,b=coords
        l,t,r,b=max(l,0),max(t,0),min(r,SIZE[0]),min(b,SIZE[1])
        if l>=r or t>=b: continue
        a={norm(v) for key in ("text","content-desc") for v in n.get(key,"").splitlines() if v.strip()}
        checked={"true":True,"false":False}.get(n.get("checked")) if n.get("checkable")=="true" else None
        result.append((a,((l+r)//2,(t+b)//2),n.get("clickable")=="true" and n.get("enabled")!="false",checked))
    return result
def labels(n): return set().union(*(row[0] for row in n))
def seen(n,s,partial=False):
    return any(norm(s) in v for v in labels(n)) if partial else norm(s) in labels(n)
def point(n,s):
    p={pt for text,pt,active,_ in n if active and norm(s) in text}
    return next(iter(p)) if len(p)==1 else None
def clean(n): return bool(labels(n)) and not any(seen(n,e,True) for e in ERRORS)
def gallery(n): return clean(n) and all(seen(n,s) for s in ("Cerca","Preferiti","Impostazioni"))
def folders(n):
    return clean(n) and all(seen(n,s) for s in ("Impostazioni","Cartelle visibili",ALBUM,"Applica","Annulla"))
def folder_checked(n,expected):
    # The same visible, uniquely identified checkbox must have the expected
    # state, not a separately matched switch elsewhere in the tree.
    matches=[checked for text,_,active,checked in n if active and norm(ALBUM) in text and checked is not None]
    return len(matches)==1 and matches[0] is expected
def filename(n):
    return clean(n) and seen(n,"Ricerca nel contenuto delle foto") and seen(n,"GalleryDemo01",True) and seen(n,ALBUM,True) and any(point(n,s) for s in ("GalleryDemo01","GalleryDemo01.png"))
def detail(n):
    return clean(n) and seen(n,ALBUM) and seen(n,"GalleryDemo01",True) and seen(n,"Dimensioni",True) and seen(n,"Data",True) and seen(n,"Preferiti") and not seen(n,"Ricerca nel contenuto delle foto")
def validate_png(raw):
    require(raw.startswith(b"\x89PNG\r\n\x1a\n") and 45<=len(raw)<=8*1024*1024,
            "PNG size/signature rejected")
    pos=8; bpp=None; ended=False; phase="header"; anc=set(); compressed=bytearray()
    allowed={b"sRGB": lambda b: len(b)==1 and b[0]<=3,
             b"gAMA": lambda b:b==struct.pack(">I",45455),
             b"cHRM": lambda b:b==struct.pack(">8I",31270,32900,64000,33000,30000,60000,15000,6000)}
    while pos<len(raw):
        require(pos+12<=len(raw),"truncated PNG chunk")
        length=struct.unpack_from(">I",raw,pos)[0];end=pos+12+length
        require(end<=len(raw),"truncated PNG payload")
        name=raw[pos+4:pos+8];payload=raw[pos+8:end-4]
        require(zlib.crc32(name+payload)&0xffffffff==struct.unpack_from(">I",raw,end-4)[0],"PNG CRC")
        if name==b"IHDR":
            require(phase=="header" and length==13,"invalid PNG header ordering")
            w,h,depth,typ,comp,filt,interlace=struct.unpack(">IIBBBBB",payload)
            require((w,h)==SIZE and depth==8 and typ in (2,6) and comp==filt==interlace==0,"unexpected PNG encoding")
            bpp=3 if typ==2 else 4;phase="ancillary"
        elif name in allowed:
            require(phase=="ancillary" and name not in anc and allowed[name](payload),
                    "unapproved or malformed PNG color metadata")
            anc.add(name)
        elif name==b"IDAT":
            require(phase in ("ancillary","data") and bpp is not None,"invalid PNG IDAT order")
            compressed.extend(payload);phase="data"
        elif name==b"IEND":
            require(phase=="data" and length==0 and end==len(raw),"PNG IEND or trailing bytes")
            ended=True;phase="end"
        else:
            raise RuntimeError("unapproved PNG chunk; possible private metadata")
        pos=end
    require(ended and bpp and compressed,"PNG payload missing")
    stride=SIZE[0]*bpp+1;expected=stride*SIZE[1];codec=zlib.decompressobj()
    decoded=codec.decompress(compressed,expected+1)
    require(codec.eof and not codec.unused_data and not codec.unconsumed_tail
        and len(decoded)==expected and all(decoded[i]<=4 for i in range(0,expected,stride)),
        "invalid PNG scanlines")
def decode(raw):
    validate_png(raw)  # Keep the original raw bytes, never re-encode or crop.
    im=Image.open(io.BytesIO(raw))
    require(im.format=="PNG" and im.size==SIZE,"PNG decoder disagrees")
    im.load()
    return im.convert("RGB")
def palette_counts(im,colors=COLORS):
    # Restrict evidence to actual photo content area, excluding bars/text.
    counts=[0]*len(colors)
    for y in range(260,1660,4):
        for x in range(40,1040,4):
            px=im.getpixel((x,y))
            for i,c in enumerate(colors):
                if max(abs(px[k]-c[k]) for k in range(3))<=25: counts[i]+=1
    return counts
def pixels_ok(stage,im):
    if stage=="gallery": return sum(n>=120 for n in palette_counts(im))>=3
    if stage=="detail": return all(n>=1200 for n in palette_counts(im,(COLORS[0],COLORS[2])))
    if stage=="search": return all(n>=15 for n in palette_counts(im,(COLORS[0],COLORS[2])))
    return stage=="folders"
def capture():
    scope()
    apk=Path("build/app/outputs/flutter-apk/app-debug.apk")
    require(apk.is_file(),"missing ephemeral debug APK")
    sdk=Path(os.environ["ANDROID_HOME"])
    aapt=sorted(sdk.glob("build-tools/*/aapt"), key=lambda x:tuple(map(int,re.findall(r"\d+",x.parent.name))))[-1]
    badging=run(str(aapt),"dump","badging",str(apk)).stdout.decode()
    require(re.search(r"(?m)^package: name='com.riccardopinato.gallerydrift' versionCode='7' versionName='0.3.3'",badging)
        and "application-debuggable" in badging and re.search(r"(?m)^native-code:.*'x86_64'",badging),
        "unexpected debug identity")
    signer=run(str(aapt.with_name("apksigner")),"verify","--print-certs",str(apk)).stdout.decode()
    require("CN=Android Debug" in signer and signer.count("certificate SHA-256 digest:")==1,"not sole debug signer")
    serial=run("adb","get-serialno").stdout.decode().strip()
    require(re.fullmatch(r"emulator-\d+",serial),"not emulator")
    def adb(*a,timeout=30,check=True): return run("adb","-s",serial,*a,timeout=timeout,check=check)
    def shell(*a,timeout=30): return adb("shell",*a,timeout=timeout).stdout.decode(errors="replace").strip()
    require(shell("getprop","ro.kernel.qemu")=="1" or shell("getprop","ro.boot.qemu")=="1","not disposable QEMU")
    def emulator_identity():
        return ((shell("getprop","ro.kernel.qemu")=="1" or shell("getprop","ro.boot.qemu")=="1")
                and shell("getprop","ro.build.version.sdk")=="35"
                and shell("getprop","ro.product.cpu.abi")=="x86_64"
                and run("adb","get-serialno").stdout.decode().strip()==serial)
    require(emulator_identity(),"unexpected SDK/ABI/emulator identity")
    require(f"package:{PKG}" not in shell("pm","list","packages",PKG).splitlines(),"installed app already exists")
    shell("cmd","connectivity","airplane-mode","enable");shell("svc","wifi","disable");shell("svc","data","disable")
    def offline_snapshot():
        return (shell("settings","get","global","airplane_mode_on")=="1"
                and shell("settings","get","global","wifi_on")=="0"
                and shell("settings","get","global","mobile_data")=="0"
                and bool(re.search(r"(?im)^\s*Wifi is disabled\s*$",shell("cmd","wifi","status")))
                and bool(re.search(r"(?im)^\s*Active default network: (none|null)\s*$",shell("dumpsys","connectivity"))))
    def initial_offline():
        for _ in range(20):
            if offline_snapshot():
                time.sleep(1)
                if offline_snapshot():return
            time.sleep(1)
        raise RuntimeError("initial stable offline boundary not verified")
    def network_guard():
        # No reassertion or recovery after app installation. Any transition
        # terminates the capture, with no artifact uploaded.
        require(offline_snapshot(),"offline boundary lost")
        time.sleep(1)
        require(offline_snapshot(),"offline boundary not stable")
    initial_offline()
    shell("wm","size","1080x1920");shell("wm","density","360")
    shell("settings","put","system","font_scale","1.0")
    shell("settings","put","system","accelerometer_rotation","0")
    shell("settings","put","system","user_rotation","0")
    def display_guard():
        require(bool(re.search(r"(?m)^Override size: 1080x1920\s*$",shell("wm","size")))
            and bool(re.search(r"(?m)^Override density: 360\s*$",shell("wm","density")))
            and float(shell("settings","get","system","font_scale"))==1.0
            and shell("settings","get","system","accelerometer_rotation")=="0"
            and shell("settings","get","system","user_rotation")=="0","wrong display")
    display_guard()
    shell("input","keyevent","KEYCODE_WAKEUP");shell("wm","dismiss-keyguard")
    # Fresh fixture media only. Audit MediaStore via actual public provider,
    # never patch app preferences or claim a real user's permission interaction.
    folder="/sdcard/Pictures/"+ALBUM
    require(adb("shell","test","!","-e",folder,check=False).returncode==0,"fixture folder already exists")
    shell("mkdir","-p",folder)
    with tempfile.TemporaryDirectory() as d:
        for i,name in enumerate(FILES):
            f=Path(d)/name;generate(i).save(f)
            adb("push",str(f),folder+"/"+name)
            require(sha(adb("exec-out","cat",folder+"/"+name).stdout)==sha(f.read_bytes()),"fixture push failed")
            shell("am","broadcast","-a","android.intent.action.MEDIA_SCANNER_SCAN_FILE","-d","file://"+folder+"/"+name)
    def media_ready():
        rows=shell("content","query","--uri","content://media/external/images/media","--projection","_display_name:relative_path")
        names=re.findall(r"_display_name=([^,\n]+), relative_path=Pictures/"+ALBUM+r"/(?=,|$)",rows,re.M)
        return sorted(names)==sorted(FILES)
    for _ in range(35):
        if media_ready():break
        time.sleep(1)
    else: raise RuntimeError("synthetic album not indexed by MediaStore")
    network_guard();require(emulator_identity(),"emulator changed before install")
    adb("install",str(apk),timeout=180)
    network_guard();require(emulator_identity(),"emulator changed after install")
    shell("pm","grant",PKG,"android.permission.READ_MEDIA_IMAGES")
    require(re.search(r"android.permission.READ_MEDIA_IMAGES: granted=true",shell("dumpsys","package",PKG)),"fixture permission absent")
    network_guard();display_guard()
    shell("am","start","-W","-a","android.intent.action.MAIN","-c","android.intent.category.LAUNCHER","-n",PKG+"/.MainActivity",timeout=90)
    network_guard();display_guard()
    pid=shell("pidof",PKG);require(pid.isdigit(),"unique process absent")
    def front():
        windows=shell("dumpsys","window","windows")
        matches=re.findall(r"(?m)^\s*mCurrentFocus=Window\{[^\n]*?\bu\d+\s+([^/\s}]+)/([^\s}]+)\}",windows)
        return shell("pidof",PKG)==pid and len(matches)==1 and matches[0] in ((PKG,".MainActivity"),(PKG,PKG+".MainActivity"))
    def fresh():
        if not front(): return None
        p=f"/data/local/tmp/gallery-shot-{time.monotonic_ns()}.xml"
        try:
            r=adb("shell","uiautomator","dump",p,check=False,timeout=18)
            if r.returncode or not re.search(rb"dumped to:\s*"+re.escape(p.encode())+rb"(?=\s|$)",r.stdout+r.stderr):return None
            xml=adb("exec-out","cat",p,check=False)
            if xml.returncode or not xml.stdout or not front():return None
            return nodes(xml.stdout)
        except (ET.ParseError,subprocess.TimeoutExpired):return None
        finally: adb("shell","rm","-f",p,check=False)
    def wait(stage,predicate):
        until=time.monotonic()+80; samples=0
        while time.monotonic()<until:
            n=fresh()
            if n:
                samples+=1
                if predicate(n):return n
            time.sleep(1)
        print("GALLERY_DIAGNOSTIC",json.dumps({"stage":stage,"fresh_samples":samples,"front":front()}),flush=True)
        raise RuntimeError("required UI state absent: "+stage)
    def tap(name):
        n=wait("target:"+name,lambda x:point(x,name) is not None)
        x,y=point(n,name);shell("input","tap",str(x),str(y))
    shots={}
    def shot(name,stage,predicate):
        until=time.monotonic()+40
        while time.monotonic()<until:
            network_guard();display_guard();require(emulator_identity(),"emulator changed")
            before=wait(stage,predicate)
            network_guard()
            raw=adb("exec-out","screencap","-p").stdout;im=decode(raw)
            after=fresh()
            network_guard();display_guard();require(emulator_identity(),"emulator changed")
            if after and predicate(after) and labels(before)==labels(after) and pixels_ok(stage,im):
                shots[name]=raw;return
            time.sleep(1)
        raise RuntimeError("visible fixture pixels/UI not verified: "+stage)
    # First select only the fixture album via the normal production UI.
    tap("Impostazioni")
    wait("album initially unchecked",lambda n:folders(n) and folder_checked(n,False))
    tap(ALBUM)
    wait("album checkbox selected",lambda n:folders(n) and folder_checked(n,True))
    tap("Applica")
    shot(SHOTS[0],"gallery",gallery)
    tap("Impostazioni")
    shot(SHOTS[1],"folders",lambda n:folders(n) and folder_checked(n,True))
    tap("Annulla")
    tap("Cerca")
    wait("search entry",lambda n:seen(n,"Ricerca nel contenuto delle foto"))
    shell("input","text","GalleryDemo01");shell("input","keyevent","66")
    shot(SHOTS[2],"search",filename)
    n=wait("filename result",filename)
    pts={p for s in ("GalleryDemo01","GalleryDemo01.png") if (p:=point(n,s))}
    require(len(pts)==1,"filename result ambiguous")
    x,y=next(iter(pts));shell("input","tap",str(x),str(y))
    shot(SHOTS[3],"detail",detail)
    network_guard();display_guard();require(emulator_identity(),"emulator changed before artifact")
    require(media_ready() and set(shots)==set(SHOTS)
        and len({sha(b) for b in shots.values()})==4,"final evidence mismatch")
    out=Path("build/gallerydrift-screenshots");require(not out.exists(),"stale output")
    out.mkdir(parents=True)
    for name in SHOTS:(out/name).write_bytes(shots[name])
    require(set(p.name for p in out.iterdir())==set(SHOTS),"artifact allowlist")
    print("GALLERY_SCREENSHOT_EVIDENCE",json.dumps({"source":os.environ["GITHUB_SHA"],"run":os.environ["GITHUB_RUN_ID"],
          "fixture":"synthetic DEMO plates; app actual debug UI; filename search, no visual indexing",
          "screenshots":[{"file":n,"sha256":sha(shots[n]),"width":SIZE[0],"height":SIZE[1]} for n in SHOTS],
          "visual_review":"NOT_VERIFIED","store_ready":False}))
class Tests(unittest.TestCase):
    def ns(self,*labels):return [(set(map(norm,labels)),(1,2),True,None)]
    def test_gallery(self):
        n=self.ns("Cerca","Preferiti","Impostazioni")
        self.assertTrue(gallery(n))
        self.assertFalse(gallery(n+self.ns("Nessuna foto disponibile")))
        self.assertFalse(gallery(self.ns("Cerca","Impostazioni")))
    def test_folders(self):
        good=self.ns("Impostazioni","Cartelle visibili",ALBUM,"Applica","Annulla")
        self.assertTrue(folders(good))
        self.assertFalse(folders(good+self.ns("Accesso alle foto negato")))
        self.assertFalse(folders(self.ns("Impostazioni","Cartelle visibili","Applica","Annulla")))
        self.assertFalse(folder_checked(good,True))
        checked=[({norm(ALBUM)},(300,400),True,True)]
        unchecked=[({norm(ALBUM)},(300,400),True,False)]
        self.assertTrue(folder_checked(good+checked,True))
        self.assertTrue(folder_checked(good+unchecked,False))
        self.assertFalse(folder_checked(good+unchecked,True))
        self.assertFalse(folder_checked(good+checked+unchecked,True))
    def test_search_detail(self):
        s=self.ns("Ricerca nel contenuto delle foto","GalleryDemo01.png",ALBUM)
        d=self.ns(ALBUM,"GalleryDemo01.png","Dimensioni: 640×480","Data: ...","Preferiti")
        self.assertTrue(filename(s));self.assertTrue(detail(d))
        self.assertFalse(detail(s));self.assertFalse(filename(d))
        self.assertFalse(detail(d+self.ns("Riprova")))
    def test_synthetic_pixels(self):
        blank=Image.new("RGB",SIZE,(16,17,23))
        self.assertFalse(pixels_ok("gallery",blank));self.assertFalse(pixels_ok("detail",blank))
        show=blank.copy();show.paste(generate(0).resize((900,675)),(90,500))
        self.assertFalse(pixels_ok("gallery",show));self.assertTrue(pixels_ok("detail",show))
        show=blank.copy();show.paste(generate(0).resize((440,330)),(70,450))
        show.paste(generate(1).resize((440,330)),(550,950))
        self.assertTrue(pixels_ok("gallery",show))
        show=blank.copy();show.paste(generate(1).resize((900,675)),(90,500))
        self.assertFalse(pixels_ok("detail",show))
    def test_strict_png(self):
        def chunk(name,payload):
            return struct.pack(">I",len(payload))+name+payload+struct.pack(">I",zlib.crc32(name+payload)&0xffffffff)
        sig=b"\x89PNG\r\n\x1a\n"
        header=chunk(b"IHDR",struct.pack(">IIBBBBB",*SIZE,8,2,0,0,0))
        data=chunk(b"IDAT",zlib.compress(bytes((SIZE[0]*3+1)*SIZE[1])))
        end=chunk(b"IEND",b"")
        validate_png(sig+header+chunk(b"sRGB",b"\x00")+data+end)
        for meta in (chunk(b"tEXt",b"secret\x00private"),chunk(b"iTXt",b"private"),
                     chunk(b"eXIf",b"private"),chunk(b"iCCP",b"profile"),chunk(b"sRGB",b"\x04"),
                     chunk(b"sRGB",b"\x00")*2):
            with self.assertRaises(RuntimeError):validate_png(sig+header+meta+data+end)
        with self.assertRaises(RuntimeError):validate_png(sig+header+data+end+b"trailing")
    def test_fixture_distinct(self):
        digests={sha(generate(i).tobytes()) for i in range(len(FILES))}
        self.assertEqual(len(digests),len(FILES))
if __name__=="__main__":
    p=argparse.ArgumentParser();g=p.add_mutually_exclusive_group(required=True)
    g.add_argument("--scope",action="store_true");g.add_argument("--capture",action="store_true");g.add_argument("--self-test",action="store_true")
    a=p.parse_args()
    if a.scope:scope()
    elif a.capture:capture()
    else:unittest.main(argv=[__file__])
