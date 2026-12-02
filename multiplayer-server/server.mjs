import { randomInt } from 'node:crypto'
import { createServer } from 'node:http'
import { WebSocket, WebSocketServer } from 'ws'

const codeAlphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ'
const rooms = new Map()
const roomSize = 2
const maxConnections = 120
const protocol = 1
const poseHeaderBytes = 29
const bonesExpected = 37
const server = createServer((request, response) => {
  if (request.url === '/health') {
    response.writeHead(200, { 'content-type': 'application/json' })
    response.end(JSON.stringify({ status: 'ok', protocol }))
    return
  }
  response.writeHead(404).end()
})
const sockets = new WebSocketServer({ noServer: true, maxPayload: 1200, perMessageDeflate: false })

server.on('upgrade', (request, socket, head) => {
  if (request.url !== '/jogo' || sockets.clients.size >= maxConnections) {
    socket.end('HTTP/1.1 503 Service Unavailable\r\nConnection: close\r\n\r\n')
    return
  }
  sockets.handleUpgrade(request, socket, head, (peer) => sockets.emit('connection', peer))
})

function send(peer, data) {
  if (peer.readyState === WebSocket.OPEN) peer.send(JSON.stringify(data))
}

function makeCode() {
  let code
  do {
    code = Array.from({ length: 6 }, () => codeAlphabet[randomInt(codeAlphabet.length)]).join('')
  } while (rooms.has(code))
  return code
}

function enterRoom(peer, request) {
  if (request?.version !== protocol) {
    send(peer, { type: 'error', message: 'Atualize o jogo para entrar online.' })
    peer.close(1002)
    return
  }
  const creating = request.type === 'create'
  const code = creating ? makeCode() : request.code
  if (!creating && (request.type !== 'join' || typeof code !== 'string' || !/^[A-Z0-9]{6}$/.test(code))) {
    send(peer, { type: 'error', message: 'Digite o código de seis caracteres.' })
    peer.close(1008)
    return
  }
  const room = creating ? new Map() : rooms.get(code)
  if (!room || room.size >= roomSize) {
    send(peer, { type: 'error', message: room ? 'A sala está cheia.' : 'Sala não encontrada.' })
    peer.close(1008)
    return
  }
  const slot = room.has(1) ? 2 : 1
  peer.roomCode = code
  peer.slot = slot
  room.set(slot, peer)
  rooms.set(code, room)
  send(peer, { type: 'joined', code, slot, count: room.size })
  for (const other of room.values()) {
    if (other !== peer) send(other, { type: 'presence', count: room.size })
  }
}

function relayPose(peer, pose) {
  if (pose.length !== poseHeaderBytes + bonesExpected * 8 || pose[0] !== 0) return
  const now = performance.now()
  if (now - peer.lastPose < 35) return
  peer.lastPose = now
  for (let offset = 1; offset < poseHeaderBytes; offset += 4) {
    const value = pose.readFloatLE(offset)
    const limit = offset < 13 ? 512 : 8
    if (!Number.isFinite(value) || Math.abs(value) > limit) return
  }
  pose[0] = peer.slot
  for (const other of rooms.get(peer.roomCode).values()) {
    if (other !== peer && other.readyState === WebSocket.OPEN && other.bufferedAmount < 4096) {
      other.send(pose)
    }
  }
}

sockets.on('connection', (peer) => {
  peer.alive = true
  peer.lastPose = -Infinity
  const joinTimeout = setTimeout(() => peer.close(1008), 10000)
  peer.on('error', () => peer.terminate())
  peer.on('pong', () => { peer.alive = true })
  peer.on('message', (data, binary) => {
    if (peer.roomCode) {
      if (binary) relayPose(peer, data)
      return
    }
    if (binary) return peer.close(1002)
    let request
    try {
      request = JSON.parse(data.toString())
    } catch {
      return peer.close(1002)
    }
    enterRoom(peer, request)
    if (peer.roomCode) clearTimeout(joinTimeout)
  })
  peer.on('close', () => {
    clearTimeout(joinTimeout)
    if (!peer.roomCode) return
    const room = rooms.get(peer.roomCode)
    room.delete(peer.slot)
    if (!room.size) rooms.delete(peer.roomCode)
    for (const other of room.values()) send(other, { type: 'presence', count: room.size })
  })
})

setInterval(() => {
  for (const peer of sockets.clients) {
    if (!peer.alive) {
      peer.terminate()
      continue
    }
    peer.alive = false
    peer.ping()
  }
}, 20000).unref()

const port = Number(process.env.PORT || 3000)
server.listen(port, '0.0.0.0', () => console.log(`Lost Coast multiplayer · port ${port}`))
