import 'package:shelf/shelf.dart';

/// MC-115: a bare page to try a WebRTC call between two machines. It uses the
/// real login, room and call signalling of this server.
Response webRtcPocPage(Request request) {
  return Response.ok(
    _page,
    headers: {
      'content-type': 'text/html; charset=utf-8',
      'x-content-type-options': 'nosniff',
    },
  );
}

const String _page = r'''
<!doctype html>
<html lang="vi">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Thử gọi WebRTC (MC-115)</title>
<style>
  body { font-family: sans-serif; max-width: 640px; margin: 16px auto; padding: 0 12px; }
  video { width: 48%; background: #222; aspect-ratio: 4 / 3; }
  input, button { font-size: 16px; padding: 6px; margin: 3px 0; }
  #log { white-space: pre-wrap; background: #f2f2f2; padding: 8px; font-size: 13px; }
</style>
</head>
<body>
<h3>Thử gọi giữa 2 máy</h3>
<p>Mỗi máy đăng nhập một tài khoản. Máy 1 bấm "Tạo phòng", máy 2 nhập mã phòng rồi bấm "Vào phòng". Sau đó một máy bấm "Gọi".</p>
<div>
  <input id="user" placeholder="Tên đăng nhập" autocomplete="username">
  <input id="pass" type="password" placeholder="Mật khẩu" autocomplete="current-password">
  <button id="login">Đăng nhập</button>
</div>
<div>
  <button id="create">Tạo phòng</button>
  <input id="code" placeholder="Mã phòng" size="8">
  <button id="join">Vào phòng</button>
</div>
<div>
  <button id="call">Gọi video</button>
  <button id="accept">Nghe máy</button>
  <button id="hangup">Cúp máy</button>
</div>
<video id="mine" autoplay muted playsinline></video>
<video id="theirs" autoplay playsinline></video>
<div id="log"></div>
<script>
const $ = (id) => document.getElementById(id);
const stunServers = [{ urls: 'stun:stun.l.google.com:19302' }];
let token, socket, roomId, peer, stream, caller = false, pending = [], since;

function log(text) {
  $('log').textContent += new Date().toLocaleTimeString() + '  ' + text + '\n';
}

async function api(path, body) {
  const headers = { 'content-type': 'application/json' };
  if (token) headers.authorization = 'Bearer ' + token;
  const response = await fetch(path, { method: 'POST', headers, body: JSON.stringify(body) });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error ? data.error.message : response.status);
  return data;
}

function send(event, data) {
  socket.send(JSON.stringify({ event, data: { roomId, ...data } }));
}

function openSocket() {
  const scheme = location.protocol === 'https:' ? 'wss://' : 'ws://';
  socket = new WebSocket(scheme + location.host + '/ws/hub?token=' + encodeURIComponent(token));
  socket.onmessage = (message) => handle(JSON.parse(message.data)).catch((e) => log('Lỗi: ' + e.message));
  socket.onclose = () => log('Mất kết nối tới máy chủ.');
}

async function createPeer() {
  stream = await navigator.mediaDevices.getUserMedia({ video: true, audio: true });
  $('mine').srcObject = stream;
  peer = new RTCPeerConnection({ iceServers: stunServers });
  stream.getTracks().forEach((track) => peer.addTrack(track, stream));
  peer.ontrack = (e) => { $('theirs').srcObject = e.streams[0]; };
  peer.onicecandidate = (e) => { if (e.candidate) send('call:signal', { signal: { candidate: e.candidate } }); };
  peer.onconnectionstatechange = () => {
    log('Kết nối: ' + peer.connectionState);
    if (peer.connectionState === 'connected') since = Date.now();
  };
}

function closePeer() {
  if (since) log('Đã nối được ' + Math.round((Date.now() - since) / 1000) + ' giây.');
  if (peer) peer.close();
  if (stream) stream.getTracks().forEach((track) => track.stop());
  peer = stream = since = null;
  pending = [];
}

async function handle({ event, data }) {
  if (event === 'call:incoming') { log('Có cuộc gọi đến, bấm "Nghe máy".'); }
  if (event === 'call:ringing') { log('Đang đổ chuông...'); }
  if (event === 'call:accepted' && caller) {
    await createPeer();
    await peer.setLocalDescription(await peer.createOffer());
    send('call:signal', { signal: { description: peer.localDescription } });
  }
  if (event === 'call:signal') {
    const signal = data.signal;
    if (signal.description) {
      if (!peer) await createPeer();
      await peer.setRemoteDescription(signal.description);
      for (const candidate of pending.splice(0)) await peer.addIceCandidate(candidate);
      if (signal.description.type === 'offer') {
        await peer.setLocalDescription(await peer.createAnswer());
        send('call:signal', { signal: { description: peer.localDescription } });
      }
    } else if (signal.candidate) {
      if (peer && peer.remoteDescription) await peer.addIceCandidate(signal.candidate);
      else pending.push(signal.candidate);
    }
  }
  if (['call:ended', 'call:rejected', 'call:cancelled', 'call:no_answer'].includes(event)) {
    log(event === 'call:no_answer' ? 'Không trả lời' : 'Cuộc gọi đã kết thúc.');
    closePeer();
  }
  if (event === 'hub:error') log('Máy chủ báo: ' + data.message);
}

function action(id, run) {
  $(id).onclick = () => Promise.resolve().then(run).catch((e) => log('Lỗi: ' + e.message));
}

action('login', async () => {
  const result = await api('/api/auth/login', { identifier: $('user').value, password: $('pass').value });
  token = result.accessToken;
  $('pass').value = '';
  openSocket();
  log('Đã đăng nhập.');
});

function enter(result) {
  roomId = result.room.id;
  $('code').value = result.room.roomCode;
  send('room:join', {});
  log('Đã ở trong phòng ' + result.room.roomCode + '.');
}

action('create', async () => enter(await api('/api/rooms', { name: 'Phòng thử gọi', type: 'public', timeMinutes: 0 })));
action('join', async () => enter(await api('/api/rooms/join', { code: $('code').value })));
action('call', () => { caller = true; send('call:invite', { video: true }); });
action('accept', async () => { caller = false; await createPeer(); send('call:accept', {}); });
action('hangup', () => { send('call:end', {}); closePeer(); });
</script>
</body>
</html>
''';
