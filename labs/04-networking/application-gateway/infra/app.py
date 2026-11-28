#!/usr/bin/env python3
"""KodeKloud AZ-104 Application Gateway backend, adapted from the course LB app.

Python standard library only: private backend VMs need no package downloads.
APPGWDEMO_GROUP identifies the red, green or blue pool. Each backend serves its
own prefix and the root path, preserving the original request path in its output.
"""
import html
import ipaddress
import json
import os
import socket
import sys
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit


def env(name, default=''):
    return os.environ.get('APPGWDEMO_' + name, default)


CFG = {
    'name': env('NAME') or socket.gethostname(),
    'label': env('LABEL') or env('NAME') or socket.gethostname(),
    'group': env('GROUP').strip('/').lower(),
    'color': env('COLOR', '#34495e'),
    'port': int(env('PORT', '80')),
    'hide_client': env('HIDE_CLIENT') == '1',
}
GROUPS = ('red', 'green', 'blue')
if CFG['group'] and CFG['group'] not in GROUPS:
    raise ValueError('APPGWDEMO_GROUP must be red, green or blue.')

CLIENT_HEADERS = ('x-forwarded-for', 'x-azure-clientip', 'x-azure-socketip', 'x-real-ip', 'forwarded', 'client-ip', 'true-client-ip')
META = {'region': '', 'zone': '', 'vmSize': '', 'privateIp': ''}
STARTED = time.time()
SERVED = {'n': 0}
LOCK = threading.Lock()


def load_imds():
    url = 'http://169.254.169.254/metadata/instance?api-version=2021-02-01'
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    for _ in range(60):
        try:
            with opener.open(urllib.request.Request(url, headers={'Metadata': 'true'}), timeout=3) as response:
                data = json.load(response)
            address = data['network']['interface'][0]['ipv4']['ipAddress'][0]
            META.update(region=data['compute'].get('location', '').lower(),
                        zone=data['compute'].get('zone', ''),
                        vmSize=data['compute'].get('vmSize', ''),
                        privateIp=address.get('privateIpAddress', ''))
            return
        except (OSError, ValueError, KeyError, IndexError) as error:
            print('Azure metadata unavailable: %s' % error, file=sys.stderr, flush=True)
            time.sleep(5)
    print('ERROR: Azure metadata did not become available.', file=sys.stderr, flush=True)


def esc(value):
    return html.escape(str(value), quote=True)


def pool_base():
    return '/' + CFG['group'] + '/' if CFG['group'] else '/'


def shown_headers(handler):
    return {key: ('hidden' if CFG['hide_client'] and key.lower() in CLIENT_HEADERS else value)
            for key, value in handler.headers.items()}


def shown_client(handler):
    address = handler.client_address[0]
    if not CFG['hide_client']:
        return address
    return address if ipaddress.ip_address(address).is_private else 'hidden'


STYLE = """
*{box-sizing:border-box}html,body{min-height:100%%;margin:0}
body{font-family:-apple-system,"Segoe UI",Roboto,Helvetica,Arial,sans-serif;color:#fff;
 background:%(color)s linear-gradient(rgba(0,0,0,.16),rgba(0,0,0,.42))}
main{max-width:1180px;width:100%%;margin:0 auto;padding:32px 40px}
.top{letter-spacing:.14em;text-transform:uppercase;font-size:15px;opacity:.85}
h1{font-size:clamp(54px,9vw,120px);line-height:1;margin:.2em 0 .1em;font-weight:800;letter-spacing:-.02em;overflow-wrap:anywhere}
.sub{font-size:clamp(22px,2.6vw,34px);margin:0 0 22px}
.chips{display:flex;flex-wrap:wrap;gap:10px;margin-bottom:26px}
.chip{background:rgba(255,255,255,.18);border:1px solid rgba(255,255,255,.32);border-radius:999px;padding:7px 16px;font-size:20px}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(250px,100%%),1fr));gap:12px}
.cell{background:rgba(0,0,0,.28);border-radius:14px;padding:12px 16px;min-width:0}
.cell b{display:block;font-size:13px;letter-spacing:.1em;text-transform:uppercase;opacity:.8;margin-bottom:3px}
.cell span{font-size:21px;font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;overflow-wrap:anywhere}
details{margin-top:16px;overflow-wrap:anywhere}summary{cursor:pointer;font-size:17px}
table{border-collapse:collapse;table-layout:fixed;margin-top:10px;font-size:16px;width:100%%}
td{padding:4px 12px 4px 0;vertical-align:top;font-family:ui-monospace,Menlo,Consolas,monospace;overflow-wrap:anywhere}
td:first-child{width:35%%;opacity:.8}
.links{margin-top:20px;display:flex;gap:22px;flex-wrap:wrap;font-size:19px}a{color:#fff}
"""


def page(handler, context):
    headers = ''.join('<tr><td>%s</td><td>%s</td></tr>' % (esc(key), esc(value))
                      for key, value in shown_headers(handler).items())
    chips = [value for value in (
        'Zone ' + META['zone'] if META['zone'] else 'No zone',
        META['region'], META['privateIp'] or context['destination'], META['vmSize']) if value]
    cells = [
        ('Client IP (TCP peer)', context['client']),
        ('X-Forwarded-For', context['xff'] or '(none)'),
        ('X-Forwarded-Proto', context['forwarded_proto'] or '(none)'),
        ('Destination IP', context['destination']),
        ('Host header', context['host']),
        ('Path as received', context['path']),
        ('Requests served', context['served']),
        ('Backend protocol', 'http ' + context['version']),
    ]
    return ('<!doctype html><html lang="en"><head><meta charset="utf-8">'
            '<meta name="viewport" content="width=device-width,initial-scale=1">'
            '<title>%s | KodeKloud AZ-104 Application Gateway</title><style>%s</style></head>'
            '<body><main><div class="top">KodeKloud &middot; AZ-104 &middot; Azure Application Gateway</div>'
            '<h1>%s</h1><p class="sub">%s pool</p><div class="chips">%s</div>'
            '<div class="grid">%s</div>'
            '<details><summary>All request headers</summary><table>%s</table></details>'
            '<div class="links"><a href="%swatch">Application Gateway live view</a>'
            '<a href="%sapi/whoami">JSON</a><a href="%shealthz">Health</a></div>'
            '</main></body></html>') % (
        esc(CFG['label']), STYLE % {'color': CFG['color']}, esc(CFG['label']),
        esc(CFG['group'].capitalize() or 'Backend'),
        ''.join('<span class="chip">%s</span>' % esc(value) for value in chips),
        ''.join('<div class="cell"><b>%s</b><span>%s</span></div>' % (esc(key), esc(value)) for key, value in cells),
        headers, esc(pool_base()), esc(pool_base()), esc(pool_base()))


WATCH = """<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Application Gateway Live View | KodeKloud AZ-104</title><style>
*{box-sizing:border-box}body{margin:0;background:#0b1220;color:#e6edf7;font-family:-apple-system,"Segoe UI",Roboto,Helvetica,Arial,sans-serif}
.wrap{max-width:1500px;margin:0 auto;padding:26px 36px}
.course{color:#7edcff;letter-spacing:.12em;text-transform:uppercase;font-size:15px;margin-bottom:14px}
a{color:#7edcff}header{display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:12px}
h1{font-size:34px;margin:0;overflow-wrap:anywhere}h2{font-size:15px;letter-spacing:.12em;text-transform:uppercase;color:#8fa3bf;margin:26px 0 10px}
.ctl{display:flex;gap:10px;align-items:center;color:#8fa3bf;font-size:17px;flex-wrap:wrap}
select,button{font:inherit;border-radius:8px;border:1px solid #2b3a55;background:#14203a;color:#e6edf7;padding:6px 14px;cursor:pointer}
#cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(270px,100%),1fr));gap:14px}
.card{border-radius:16px;padding:16px 18px;color:#fff;min-height:132px}
.card .n{font-size:30px;font-weight:800}.card .c{font-size:17px}
.bar{height:8px;border-radius:4px;background:rgba(255,255,255,.28);margin-top:12px}
.bar i{display:block;height:100%;border-radius:4px;background:#fff}
#strip{display:flex;flex-wrap:wrap;gap:5px}.sq{width:34px;height:34px;border-radius:7px;display:grid;place-items:center;font-size:14px;color:#fff;font-weight:700}
.sq.bad{background:#3b0d12;border:2px solid #ff4d5e}.sq.new{outline:3px solid #fff}
#stats{display:flex;gap:34px;flex-wrap:wrap}.stat b{display:block;font-size:34px}.stat span{color:#8fa3bf;font-size:15px;text-transform:uppercase}
#log{list-style:none;margin:0;padding:0;font:18px ui-monospace,Menlo,Consolas,monospace;overflow-wrap:anywhere}
#log li{padding:5px 0;border-bottom:1px solid #1b2943}#log .bad{color:#ff8a95}#log .good{color:#7ee2a8}#log .sw{color:#ffd479}
</style></head><body><div class="wrap">
<div class="course">KodeKloud &middot; AZ-104 &middot; Azure Application Gateway</div>
<header><h1>Application Gateway Live View</h1><div class="ctl">
Ask every <select id="every"><option value="250">0.25 s</option><option value="500">0.5 s</option><option value="1000" selected>1 s</option><option value="2000">2 s</option></select>
<button id="toggle">Pause</button><button id="reset">Reset</button><a href="__BASE_PATH__">Backend details</a></div></header>
<p id="where"></p><h2>Who answered</h2><div id="cards"></div>
<h2>Last 60 responses (newest on the right)</h2><div id="strip"></div>
<h2>Numbers</h2><div id="stats">
<div class="stat"><b id="sTotal">0</b><span>requests</span></div><div class="stat"><b id="sFail">0</b><span>failed</span></div>
<div class="stat"><b id="sGap">0.0 s</b><span>longest outage</span></div><div class="stat"><b id="sMs">-</b><span>last response</span></div></div>
<h2>Events</h2><ul id="log"></ul></div><script>
const base=__BASE_JSON__,q=new URLSearchParams(location.search);
let every=+(q.get('every')||1000),limit=+(q.get('timeout')||4000),running=q.get('autostart')!=='0';
const S={servers:new Map(),strip:[],total:0,fail:0,lastOk:null,lastServer:null,failSince:null,maxGap:0};
const $=id=>document.getElementById(id);
const safe=value=>String(value??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
$('every').value=String(every);$('where').textContent=location.host+' | '+base;
function log(cls,text){const li=document.createElement('li');li.className=cls;li.textContent=text;$('log').prepend(li);while($('log').children.length>40)$('log').lastChild.remove()}
function draw(){
  const total=[...S.servers.values()].reduce((sum,s)=>sum+s.n,0)||1;
  $('cards').innerHTML=[...S.servers.values()].sort((a,b)=>a.name.localeCompare(b.name)).map(s=>
    '<div class="card" style="background:'+safe(s.color)+'"><div class="n">'+safe(s.label)+'</div><div class="c">'+s.n+' responses &middot; '+Math.round(100*s.n/total)+'%</div>'+
    '<div class="c">'+safe([s.group+' pool',s.zone?'zone '+s.zone:'',s.region,s.privateIp].filter(Boolean).join(' | '))+'</div><div class="bar"><i style="width:'+(100*s.n/total)+'%"></i></div></div>').join('');
  $('strip').innerHTML=S.strip.map((r,i)=>r.ok?'<div class="sq'+(i===S.strip.length-1?' new':'')+'" style="background:'+safe(r.color)+'" title="'+safe(r.label)+'">'+safe(r.label.slice(-1))+'</div>':
    '<div class="sq bad" title="'+safe(r.why)+'">&times;</div>').join('');
  $('sTotal').textContent=S.total;$('sFail').textContent=S.fail;$('sGap').textContent=S.maxGap.toFixed(1)+' s';
}
function record(r){
  S.total++;S.strip.push(r);if(S.strip.length>60)S.strip.shift();
  if(r.ok){
    let server=S.servers.get(r.name);if(!server){server={...r,n:0};S.servers.set(r.name,server);log('good','First answer from '+r.label)}
    server.n++;$('sMs').textContent=r.ms+' ms';
    if(S.failSince!==null){const gap=(r.t-(S.lastOk??S.failSince))/1000;S.maxGap=Math.max(S.maxGap,gap);log('good','Answers again after '+gap.toFixed(1)+' s: '+r.label);S.failSince=null}
    else if(S.lastServer&&r.name!==S.lastServer&&q.get('switch')==='1')log('sw','Answer moved to '+r.label);
    S.lastOk=r.t;S.lastServer=r.name;
  }else{S.fail++;if(S.failSince===null){S.failSince=r.t;log('bad','No good answer: '+r.why)}}
  draw();
}
async function tick(){
  const started=performance.now(),controller=new AbortController(),timer=setTimeout(()=>controller.abort(),limit);
  let result;
  try{
    const response=await fetch(base+'api/whoami?_='+Date.now()+Math.random().toString(36).slice(2),{cache:'no-store',signal:controller.signal});
    if(!response.ok)result={ok:false,why:'HTTP '+response.status};
    else{const data=await response.json();result={ok:true,name:data.server,label:data.label,color:data.color,group:data.group,zone:data.zone,region:data.region,privateIp:data.privateIp}}
  }catch(error){result={ok:false,why:error.name==='AbortError'?'No answer within '+limit/1000+' s':'Connection failed'}}
  finally{clearTimeout(timer)}
  result.ms=Math.round(performance.now()-started);result.t=Date.now();record(result);
}
async function loop(){while(true){const started=performance.now();if(running)await tick();await new Promise(resolve=>setTimeout(resolve,Math.max(50,every-(performance.now()-started))))}}
$('every').onchange=event=>every=+event.target.value;
$('toggle').onclick=()=>{running=!running;$('toggle').textContent=running?'Pause':'Resume'};
$('reset').onclick=()=>{S.servers.clear();S.strip=[];S.total=S.fail=0;S.maxGap=0;S.lastOk=S.lastServer=S.failSince=null;$('log').innerHTML='';$('sMs').textContent='-';draw()};
$('toggle').textContent=running?'Pause':'Resume';loop();
</script></body></html>"""


class Handler(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    server_version = 'az104-appgw-web'
    sys_version = ''
    timeout = 15

    def version_string(self):
        return self.server_version

    def log_message(self, fmt, *args):
        print('%s %s "%s" %s' % (self.client_address[0], self.headers.get('Host', '-'),
                                self.requestline, args[1] if len(args) > 1 else '-'), flush=True)

    def send_body(self, code, body, content_type):
        data = body.encode('utf-8')
        self.send_response(code)
        self.send_header('Content-Type', content_type)
        self.send_header('Content-Length', str(len(data)))
        self.send_header('Cache-Control', 'no-store')
        self.send_header('X-Served-By', CFG['name'])
        self.send_header('X-Backend-Pool', CFG['group'])
        self.send_header('Connection', 'close')
        self.end_headers()
        if self.command != 'HEAD':
            self.wfile.write(data)
        self.close_connection = True

    def context(self):
        with LOCK:
            SERVED['n'] += 1
            served = SERVED['n']
        forwarded_for = self.headers.get('X-Forwarded-For', '')
        return {
            'client': shown_client(self),
            'xff': 'hidden' if forwarded_for and CFG['hide_client'] else forwarded_for,
            'forwarded_proto': self.headers.get('X-Forwarded-Proto', ''),
            'destination': self.connection.getsockname()[0],
            'host': self.headers.get('Host', ''),
            'path': self.path,
            'served': served,
            'version': self.request_version,
        }

    def facts(self, context):
        return {
            'server': CFG['name'], 'label': CFG['label'], 'group': CFG['group'], 'color': CFG['color'],
            'region': META['region'], 'zone': META['zone'], 'vmSize': META['vmSize'],
            'privateIp': META['privateIp'], 'clientIp': context['client'],
            'forwardedFor': context['xff'], 'forwardedProto': context['forwarded_proto'],
            'destinationIp': context['destination'], 'host': context['host'], 'path': context['path'],
            'scheme': 'http', 'httpVersion': context['version'],
            'requestsServed': context['served'], 'uptimeSeconds': int(time.time() - STARTED),
            'headers': shown_headers(self),
        }

    def not_found(self, message):
        return ('<!doctype html><html lang="en"><head><meta charset="utf-8">'
                '<meta name="viewport" content="width=device-width,initial-scale=1">'
                '<title>404 | KodeKloud AZ-104 Application Gateway</title></head>'
                '<body style="font:26px sans-serif;margin:12vh 10vw;background:#101d35;color:#fff">'
                '<p>KodeKloud &middot; AZ-104 &middot; Azure Application Gateway</p>'
                '<h1>404</h1><p>%s</p><a href="%s" style="color:#7edcff">Backend details</a></body></html>'
                % (esc(message), esc(pool_base())))

    def route(self):
        path = urlsplit(self.path).path or '/'
        first = path.strip('/').split('/')[0].lower()
        if first in GROUPS:
            if first != CFG['group']:
                return self.send_body(404, self.not_found(
                    'This is %s in the %s pool. A routing rule sent /%s to the wrong pool.'
                    % (CFG['label'], CFG['group'], first)), 'text/html; charset=utf-8')
            path = '/' + '/'.join(path.strip('/').split('/')[1:])
        if path == '/healthz':
            return self.send_body(200, 'ok\n', 'text/plain; charset=utf-8')
        context = self.context()
        if path in ('/', '/index.html'):
            return self.send_body(200, page(self, context), 'text/html; charset=utf-8')
        if path == '/watch':
            body = WATCH.replace('__BASE_PATH__', esc(pool_base())).replace('__BASE_JSON__', json.dumps(pool_base()))
            return self.send_body(200, body, 'text/html; charset=utf-8')
        if path == '/api/whoami':
            return self.send_body(200, json.dumps(self.facts(context), indent=2) + '\n', 'application/json')
        return self.send_body(404, self.not_found('%s has no page at %s.' % (CFG['label'], path)), 'text/html; charset=utf-8')

    do_GET = do_HEAD = route

    def do_POST(self):
        self.send_body(405, 'GET and HEAD only\n', 'text/plain; charset=utf-8')

    do_PUT = do_DELETE = do_PATCH = do_POST


class DemoServer(ThreadingHTTPServer):
    daemon_threads = True
    request_queue_size = 128


if __name__ == '__main__':
    threading.Thread(target=load_imds, daemon=True).start()
    print('az104-appgw-web %s listening on %d' % (CFG['name'], CFG['port']), flush=True)
    DemoServer(('0.0.0.0', CFG['port']), Handler).serve_forever()
