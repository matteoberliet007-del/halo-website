"""Publish only a strictly newer, independently verified Sparkle release."""
from pathlib import Path
import base64, hashlib, plistlib, re, shutil, subprocess, sys, tempfile, zipfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
BASE = 'https://raw.githubusercontent.com/matteoberliet007-del/halo-website/main/'
KEY = 'TWUb1Hta736VYiJykZlzHbKsQfvUMq2cQ/OOtV26qX8='
NS = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'
def require(test, msg):
    if not test:
        raise ValueError(msg)

def check_signature(data, sig):
    require(len(base64.b64decode(sig, validate=True)) == 64, 'Signature mal formée')
    with tempfile.TemporaryDirectory() as d:
        path = Path(d)/'data'
        path.write_bytes(data)
        subprocess.run(['xcrun','swift',str(ROOT/'ci/verify.swift'),str(path),sig],check=True)

def parse_feed(raw):
    trailer = re.search(rb'<!-- sparkle-signatures:\s*edSignature: (\S+)\s+length: (\d+)\s*-->\s*\Z', raw)
    require(trailer and int(trailer[2]) == trailer.start(), 'Fin du flux non signée ou invalide')
    check_signature(raw[:trailer.start()], trailer[1].decode())
    items = ET.fromstring(raw).findall('./channel/item')
    require(items, 'Aucune version dans le flux')
    return max(items, key=lambda it: int(it.findtext(NS+'version')))

def numbers(version):
    require(re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+',version), 'Version incorrecte')
    return tuple(map(int,version.split('.')))

def publish(site, out):
    info = plistlib.loads((ROOT/'Halo/Info.plist').read_bytes())
    version, build = info['CFBundleShortVersionString'], info['CFBundleVersion']
    numbers(version)
    require(info['SUPublicEDKey']==KEY and info['SUFeedURL']==BASE+'updates/appcast.xml'
            and info['SURequireSignedFeed'] and info['SUVerifyUpdateBeforeExtraction']
            and info['CFBundleIdentifier']=='fr.matteo.halo', 'Paramètres Sparkle modifiés')
    name = 'Halo-'+version+'-Mac.zip'
    archive = out/'archives'/name
    data = archive.read_bytes()
    with zipfile.ZipFile(archive) as z:
        require(z.testzip() is None and plistlib.loads(z.read('Halo.app/Contents/Info.plist'))==info,
                'Archive corrompue ou paramètres de version différents')
    live = site/'updates/appcast.xml'
    current = parse_feed(live.read_bytes())
    old = current.findtext(NS+'shortVersionString')
    require(numbers(version)>numbers(old) and int(build)>int(current.findtext(NS+'version')),
            'Cette version ou ce numéro de compilation est déjà publié ou dépassé')
    signed = (out/'appcast.xml').read_bytes()
    item = parse_feed(signed)
    require(item.findtext(NS+'shortVersionString')==version and item.findtext(NS+'version')==build,
            'Version du flux différente du binaire')
    enclosure = item.find('enclosure')
    require(enclosure.get('url')==BASE+'downloads/'+name and int(enclosure.get('length'))==len(data),
            'URL ou taille de fichier incorrecte')
    check_signature(data,enclosure.attrib[NS+'edSignature'])
    dest = site/'downloads'/name
    require(not dest.exists(), 'Cette archive existe déjà')
    page = site/'index.html'
    html = page.read_text()
    for before, after in [('downloads/Halo-'+old+'-Mac.zip','downloads/'+name),
                          ('Version '+old+' ·','Version '+version+' ·')]:
        require(html.count(before)==1, 'Lien de téléchargement ou version du site inattendu')
        html = html.replace(before,after)
    dest.write_bytes(data)
    live.write_bytes(signed)
    page.write_text(html)
    print('Halo', version, 'build', build,'SHA256',hashlib.sha256(data).hexdigest())

if __name__ == '__main__':
    publish(Path(sys.argv[1]),Path(sys.argv[2]))
