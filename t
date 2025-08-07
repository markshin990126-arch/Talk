// 中文聊天室（支援一對一聊天 + 群聊 + 訊息儲存）

const express = require('express');
const session = require('express-session');
const mongoose = require('mongoose');
const bcrypt = require('bcryptjs');
const http = require('http');
const { Server } = require('socket.io');
const app = express();
const server = http.createServer(app);
const io = new Server(server);

mongoose.connect('mongodb://localhost:27017/friends-chat', {
  useNewUrlParser: true,
  useUnifiedTopology: true
});

const UserSchema = new mongoose.Schema({
  username: String,
  password: String
});

const MessageSchema = new mongoose.Schema({
  sender: String,
  receiver: String, // null = 群聊
  text: String,
  time: String
});

const User = mongoose.model('User', UserSchema);
const Message = mongoose.model('Message', MessageSchema);

app.use(express.urlencoded({ extended: true }));
app.use(express.static('public'));
app.use(session({
  secret: 'secret123',
  resave: false,
  saveUninitialized: false
}));

function requireLogin(req, res, next) {
  if (!req.session.userId) {
    return res.redirect('/login');
  }
  next();
}

app.get('/', (req, res) => {
  if (req.session.userId) return res.redirect('/chat');
  res.redirect('/login');
});

app.get('/register', (req, res) => {
  res.send(`
    <h2>註冊</h2>
    <form method="POST">
      <input name="username" placeholder="帳號" required /><br>
      <input name="password" type="password" placeholder="密碼" required /><br>
      <label><input type="checkbox" name="agree" required> 我同意<a href="/terms" target="_blank">用戶條款</a></label><br>
      <button type="submit">註冊</button>
    </form>
    <a href="/login">已有帳號？登入</a>
  `);
});

app.post('/register', async (req, res) => {
  const { username, password, agree } = req.body;
  if (!agree) return res.send('請同意用戶條款');

  const hash = await bcrypt.hash(password, 10);
  const user = new User({ username, password: hash });
  await user.save();
  res.redirect('/login');
});

app.get('/login', (req, res) => {
  res.send(`
    <h2>登入</h2>
    <form method="POST">
      <input name="username" placeholder="帳號" required /><br>
      <input name="password" type="password" placeholder="密碼" required /><br>
      <button type="submit">登入</button>
    </form>
    <a href="/register">沒有帳號？註冊</a>
  `);
});

app.post('/login', async (req, res) => {
  const { username, password } = req.body;
  const user = await User.findOne({ username });
  if (!user) return res.send('用戶不存在');

  const match = await bcrypt.compare(password, user.password);
  if (!match) return res.send('密碼錯誤');

  req.session.userId = user._id;
  req.session.username = user.username;
  res.redirect('/chat');
});

app.get('/chat', requireLogin, async (req, res) => {
  const users = await User.find({}, 'username');
  const username = req.session.username;
  const messages = await Message.find({ receiver: null });
  res.send(`
    <h2>聊天室</h2>
    <p>你好 ${username}！<a href="/logout">登出</a></p>

    <h3>上線用戶</h3>
    <ul>
      ${users
        .filter(u => u.username !== username)
        .map(
          u => `<li>${u.username} <a href="/chat/${u.username}">私聊</a></li>`
        )
        .join('')}
    </ul>

    <h3>群組聊天</h3>
    <div id="chat" style="border:1px solid #ccc; height:200px; overflow-y:scroll; padding:5px;"></div>
    <form id="form">
      <input id="msg" autocomplete="off" placeholder="輸入群聊訊息..." />
      <button>送出</button>
    </form>

    <script src="/socket.io/socket.io.js"></script>
    <script>
      const socket = io();
      const form = document.getElementById('form');
      const msg = document.getElementById('msg');
      const chat = document.getElementById('chat');

      socket.emit('join', '${username}');

      form.addEventListener('submit', e => {
        e.preventDefault();
        socket.emit('chat message', msg.value);
        msg.value = '';
      });

      socket.on('chat message', function(data) {
        const item = document.createElement('div');
        item.innerHTML = `<b>${data.user}</b> <small>(${data.time})</small>：${data.text}`;
        chat.appendChild(item);
        chat.scrollTop = chat.scrollHeight;
      });

      const existing = ${JSON.stringify(messages)};
      existing.forEach(m => {
        const item = document.createElement('div');
        item.innerHTML = `<b>${m.sender}</b> <small>(${m.time})</small>：${m.text}`;
        chat.appendChild(item);
      });
    </script>
  `);
});

app.get('/chat/:user', requireLogin, async (req, res) => {
  const username = req.session.username;
  const otherUser = req.params.user;
  const messages = await Message.find({
    $or: [
      { sender: username, receiver: otherUser },
      { sender: otherUser, receiver: username }
    ]
  });

  res.send(`
    <h2>與 ${otherUser} 的聊天</h2>
    <a href="/chat">返回聊天室</a>
    <div id="chat" style="border:1px solid #ccc; height:300px; overflow-y:scroll; padding:5px;"></div>
    <form id="form">
      <input id="msg" autocomplete="off" placeholder="輸入訊息..." />
      <button>送出</button>
    </form>

    <script src="/socket.io/socket.io.js"></script>
    <script>
      const socket = io();
      const chat = document.getElementById('chat');
      const form = document.getElementById('form');
      const msg = document.getElementById('msg');

      form.addEventListener('submit', e => {
        e.preventDefault();
        socket.emit('private message', {
          to: '${otherUser}',
          text: msg.value
        });
        msg.value = '';
      });

      socket.on('private message', function(data) {
        const item = document.createElement('div');
        item.innerHTML = `<b>${data.user}</b> <small>(${data.time})</small>：${data.text}`;
        chat.appendChild(item);
        chat.scrollTop = chat.scrollHeight;
      });

      const existing = ${JSON.stringify(messages)};
      existing.forEach(m => {
        const item = document.createElement('div');
        item.innerHTML = `<b>${m.sender}</b> <small>(${m.time})</small>：${m.text}`;
        chat.appendChild(item);
      });

      socket.emit('join', '${username}');
    </script>
  `);
});

app.get('/terms', (req, res) => {
  res.send(`
    <h2>用戶條款</h2>
    <p>這裡可以放你的用戶條款內容。</p>
    <!-- ✏️ 在這裡填入你自己的用戶協議內容 -->
  `);
});

app.get('/logout', (req, res) => {
  req.session.destroy(() => {
    res.redirect('/login');
  });
});

const onlineUsers = new Map();

io.on('connection', (socket) => {
  let currentUser = null;

  socket.on('join', (username) => {
    currentUser = username;
    onlineUsers.set(socket.id, username);
    io.emit('user list', Array.from(onlineUsers.values()));
  });

  socket.on('chat message', async (msg) => {
    const time = new Date().toLocaleTimeString();
    const message = new Message({ sender: currentUser, receiver: null, text: msg, time });
    await message.save();
    io.emit('chat message', { user: currentUser, text: msg, time });
  });

  socket.on('private message', async ({ to, text }) => {
    const time = new Date().toLocaleTimeString();
    const message = new Message({ sender: currentUser, receiver: to, text, time });
    await message.save();
    for (const [id, name] of onlineUsers.entries()) {
      if (name === to || name === currentUser) {
        io.to(id).emit('private message', { user: currentUser, text, time });
      }
    }
  });

  socket.on('disconnect', () => {
    onlineUsers.delete(socket.id);
    io.emit('user list', Array.from(onlineUsers.values()));
  });
});

server.listen(3000, () => {
  console.log('網站運行在 http://localhost:3000');
});
