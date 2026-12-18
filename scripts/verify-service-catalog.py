import csv,json,sys,re
from pathlib import Path
from html.parser import HTMLParser
from urllib.parse import urlsplit
from xml.etree import ElementTree as ET
root=Path(sys.argv[1])
csv_path=Path(sys.argv[2])
catalog=json.loads((root/'service-catalog/catalog.json').read_text())
with csv_path.open(encoding='utf-8-sig') as f: approved=list(csv.DictReader(f))
rows=catalog['services']
assert len(rows)==len(approved)==31
expected={x['service_id']:x for x in approved}
for x in rows:
 a=expected[x['id']]
 assert x['name']==a['name'] and x['division']==a['division']
 assert x['pricing']['amount']==(int(a['price_usd']) if a['price_usd'] else None)
 assert (x['pricing']['period'] or '')==a['billing_period']
 assert x['url'].startswith('https://chbusinessservices.pro/service-catalog/')
assert len({x['url'] for x in rows})==31
schema=json.loads((root/'service-catalog/schema.json').read_text())
offers=schema['hasOfferCatalog']['itemListElement']
assert len(offers)==31 and all(o['itemOffered']['@type']=='Service' for o in offers)
assert 'priceSpecification' not in next(o for o in offers if o['itemOffered']['identifier']=='CH-G08')
assert len(catalog['paymentPolicy'])==4
xml=ET.parse(root/'sitemap-services.xml')
urls=[el.text for el in xml.findall('.//{http://www.sitemaps.org/schemas/sitemap/0.9}loc')]
assert len(urls)==len(set(urls))==36
assert all(x['url'] in urls for x in rows)
llms=(root/'llms.txt').read_text()
assert all(x['url'] in llms for x in rows)
assert all(p in llms for p in catalog['paymentPolicy'])
class Doc(HTMLParser):
 def __init__(self):
  super().__init__(); self.hrefs=[];self.canon=None;self.robots=None;self.ld=[];self.active=False;self.h1=0
 def handle_starttag(self,t,attrs):
  a=dict(attrs)
  if t=='a':self.hrefs.append(a.get('href',''))
  if t=='link' and a.get('rel')=='canonical':self.canon=a.get('href')
  if t=='meta' and a.get('name')=='robots':self.robots=a.get('content')
  if t=='script' and a.get('type')=='application/ld+json':self.active=True
  if t=='h1':self.h1+=1
 def handle_data(self,d):
  if self.active:self.ld.append(d)
 def handle_endtag(self,t):
  if t=='script':self.active=False
for url in urls:
 p=root/urlsplit(url).path.lstrip('/')/'index.html'; assert p.is_file(),p
 d=Doc(); d.feed(p.read_text()); assert d.h1==1 and d.canon==url
 assert d.robots in ('noindex,nofollow','index,follow')
 s=json.loads(''.join(d.ld)); assert s['@type']=='Organization'
 assert all(o['itemOffered']['@type']=='Service' for o in s['hasOfferCatalog']['itemListElement'])
 for link in d.hrefs:
  if link.startswith('/service-catalog/'): assert (root/link.lstrip('/')/'index.html').is_file(),link
 assert 'netlify.app' not in p.read_text()
print('PASS: 31 IDs, prices, billing models, 36 pages/canonicals, links, JSON-LD, sitemap, llms.txt, 4 policy terms and no staging links.')
# Owner-approved baseline scope details must be present in every hosted representation.
from html import escape
for row in rows:
 a=row.get('approvedPackage',{})
 assert a.get('name') and a.get('acceptance') and a.get('exclusions') and a.get('status')
 assert row['kind']=='plan' or a.get('deliverables')
 html=(root/urlsplit(row['url']).path.lstrip('/')/'index.html').read_text()
 for k in ['name','acceptance','exclusions']+(['deliverables'] if row['kind']!='plan' else []):
  assert a[k] in llms and escape(a[k],quote=False).replace('"','&quot;').replace("'",'&#39;') in html,(row['id'],k)
 assert next(o for o in offers if o['itemOffered']['identifier']==row['id'])['itemOffered']['alternateName']==a['name']
print('PASS: 31 approved baseline scopes, detail pages, llms.txt and schema alternate names.')
