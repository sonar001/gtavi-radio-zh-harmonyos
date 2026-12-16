import { deviceInfo } from '@kit.BasicServicesKit'
import { connection, socket } from '@kit.NetworkKit'
import { util } from '@kit.ArkTS'

const PAGE = `<!doctype html><html lang="zh"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>德法六号电台字幕</title><style>
body{margin:0;background:black;color:white;text-align:center;font:5vw system-ui;display:grid;place-content:center;min-height:100vh}
main{padding:4vw;white-space:pre-line}small{font-size:.68em;color:#bbc5d2}button{background:#20252a;color:white;border:0;border-radius:1em;padding:.6em 1em;margin:.2em}
nav{position:fixed;right:1em;top:1em;font-size:16px}
</style><nav><button onclick="zoom(-1)">小</button><button onclick="zoom(1)">大</button><button onclick="document.documentElement.requestFullscreen()">全屏</button></nav>
<main><div id="zh">等待字幕</div><small id="src"></small></main>
<script>
let size=5,timer;function zoom(n){size=Math.max(2,Math.min(12,size+n));document.body.style.fontSize=size+'vw'}
const feed=new EventSource('/events');
feed.onmessage=e=>{const x=JSON.parse(e.data);document.getElementById('zh').textContent=x.zh||'等待字幕';document.getElementById('src').textContent=x.src;document.body.style.color=x.color};
feed.onerror=()=>{document.getElementById('zh').textContent='等待连接';document.getElementById('src').textContent=''};
function wake(){const nav=document.querySelector('nav');nav.style.opacity=1;clearTimeout(timer);timer=setTimeout(()=>nav.style.opacity=0,3500)}
document.onpointermove=document.onpointerdown=wake;wake()
</script></html>`

interface Payload {
  sequence: number
  text: string
  source: string
  durationMs: number
}

function privateAddress(host: string): boolean {
  const parts = host.split('.')
  if (parts.length !== 4 || parts.some((v: string) => !/^\d{1,3}$/.test(v) || Number(v) > 255)) return false
  return parts[0] === '10' || (parts[0] === '192' && parts[1] === '168') ||
    (parts[0] === '172' && Number(parts[1]) >= 16 && Number(parts[1]) <= 31)
}

export class Lan {
  private server?: socket.TCPSocketServer
  private udp?: socket.UDPSocket
  private target: string = ''
  private clients: Map<number, socket.TCPSocketConnection> = new Map()
  private latest: string = ''
  private sequence: number = Date.now()
  private lastSent: number = 0

  async start(web: boolean, target: string): Promise<string> {
    if (target) {
      if (!privateAddress(target)) throw new Error('请输入接收端的局域网 IPv4 地址')
      this.target = target
      this.udp = socket.constructUDPSocketInstance()
      await this.udp.bind({ address: '0.0.0.0', port: 0 })
    }
    if (web && !canIUse('SystemCapability.Communication.NetStack')) throw new Error('设备不支持网页字幕')
    if (web && deviceInfo.sdkApiVersion < 20) throw new Error('网页字幕需要 HarmonyOS 6 或以上版本')
    if (!web) return target ? 'UDP · ' + target + ':18765' : ''
    const net = await connection.getConnectionProperties(await connection.getDefaultNet())
    const address = net.linkAddresses.find((item: connection.LinkAddress) => privateAddress(item.address.address))
    if (!address) throw new Error('网页字幕需要连接局域网')
    const host = address.address.address
    const server = socket.constructTCPSocketServerInstance()
    this.server = server
    server.on('connect', (client: socket.TCPSocketConnection) => { this.accept(client) })
    await server.listen({ address: host, port: 18766 })
    return 'http://' + host + ':18766'
  }

  private accept(client: socket.TCPSocketConnection): void {
    const id = client.clientId
    const server = this.server
    const close = (): void => {
      if (this.clients.get(id) === client) this.clients.delete(id)
      client.close().catch(() => {})
    }
    if (!this.server || this.clients.size >= 8) { close(); return }

    const timeout = setTimeout(close, 4000)
    client.on('close', () => {
      clearTimeout(timeout)
      if (this.clients.get(id) === client) this.clients.delete(id)
    })
    client.on('error', () => { clearTimeout(timeout); close() })
    let request = ''
    client.on('message', (message: socket.SocketMessageInfo) => {
      if (this.server !== server) { close(); return }
      request += util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(message.message))
      if (request.length > 8192) { close(); return }
      if (!request.includes('\r\n\r\n')) return
      clearTimeout(timeout)
      client.off('message')
      const headers = 'HTTP/1.1 200 OK\r\nCache-Control: no-store\r\nContent-Type: '
      if (request.startsWith('GET /events ')) {
        this.clients.set(id, client)
        client.send({ data: headers + 'text/event-stream\r\n\r\nretry: 2000\n\n' + this.latest })
          .catch(close)
      } else if (request.startsWith('GET / ')) {
        if (this.clients.get(id) === client) this.clients.delete(id)
        client.send({ data: headers + 'text/html; charset=utf-8\r\nConnection: close\r\n\r\n' + PAGE })
          .then(close).catch(close)
      } else close()
    })
  }

  publish(zh: string, src: string, color: string): void {
    if (!this.server && !this.udp) return
    const event = 'data: ' + JSON.stringify({ zh: zh, src: src, color: color }) + '\n\n'
    if (this.latest === event && Date.now() - this.lastSent < 1800) return
    this.latest = event
    this.lastSent = Date.now()
    this.clients.forEach((client: socket.TCPSocketConnection) => {
      client.send({ data: event }).catch(() => { this.clients.delete(client.clientId) })
    })
    if (this.udp) {
      const packet: Payload = { sequence: ++this.sequence, text: zh, source: src, durationMs: 5000 }
      const encoded = JSON.stringify(packet)
      if (util.TextEncoder.create().encodeInto(encoded).length <= 1200) {
        this.udp.send({ address: { address: this.target, port: 18765 }, data: encoded })
          .catch((err: Error) => console.error(err.message))
      }
    }
  }

  stop(): void {
    this.publish('', '', '#FFFFFF')
    this.clients.forEach((client: socket.TCPSocketConnection) => { client.close().catch(() => {}) })
    this.clients.clear()
    if (deviceInfo.sdkApiVersion >= 20) this.server?.close().catch(() => {})
    this.udp?.close().catch(() => {})
    this.server = undefined
    this.udp = undefined
    this.latest = ''
  }
}

