# 🚀 MALIX REMOTE — Advanced Remote Management Platform

MALIX REMOTE ek advanced aur secure platform hai jo Android mobile se Windows PC ko monitor aur control karne ke liye banaya gaya hai. Ye project Node.js, Flutter, aur C# (.NET) ka use karke banaya gaya hai.

## ✨ Features

- **📊 Live Monitoring:** PC ka CPU, RAM, Disk aur Battery status live dekhein.
- **⚡ Remote Commands:** Mobile se PC ko Shutdown, Restart, Lock, Sleep ya Message bhejein.
- **🖥️ Remote Screen (Screenshot):** Mobile par PC ki live screen dekhein (3-second refresh).
- **📁 File Transfer:** Mobile se PC mein files bhejein (File Transfer).
- **💬 Real-time Chat:** Mobile aur PC ke darmiyan live messages.
- **📱 QR Code Login:** Bina lamba token type kiye, sirf QR scan karke connect karein.
- **🌐 Cloud Support:** Railway/Render par host karke duniya kahi se access karein.
- **🔐 Secure:** Admin Token, SHA-256 Hashing aur Rate Limiting ke saath.
- **💻 PC App:** PC par ek alag App jisme seedha QR code nazar aata hai.
- **📦 One-Click Installer:** Server, Agent aur PC App sab ek installer mein.

## 🛠️ Technologies Used

- **Backend:** Node.js, Express, WebSocket, PostgreSQL, Multer
- **Windows Agent:** C# / .NET 10
- **Mobile App:** Flutter / Dart
- **PC App:** Flutter / Dart (Windows Desktop)
- **Installer:** Inno Setup

---

## 📖 User Guide (Aam User Ke Liye)

Agar aap ne sirf Installer download kiya hai aur system use karna chahte hain, to ye steps follow karein:

### Step 1: PC Par Setup
1. Apne PC par `MalixRemote_Setup.exe` ko double-click karein aur install karein.
2. Install hone ke baad Desktop par **MALIX REMOTE** ka icon aa jayega.
3. Us icon par double-click karein. Ye background mein Server aur Agent dono start kar dega.
4. Ek window khulegi jisme ek bara sa **QR Code** hoga.

### Step 2: Mobile Par Setup
1. Apne mobile mein **MALIX REMOTE** app install karein.
2. App kholein aur **"SCAN QR CODE"** par tap karein.
3. Camera ko PC ki screen par bane QR Code ki taraf point karein.
4. Bas! App connect ho jayegi aur aap ko Dashboard par PC ka data nazar aayega.

*(Note: Mobile aur PC dono ka ek hi Wi-Fi network par hona zaroori hai agar aap local server use kar rahe hain).*

---

## 💻 Developer Guide (Code Chalane Ke Liye)

Agar aap is project par kaam karna chahte hain, to ye steps follow karein:

### Requirements
- Node.js (v18+)
- .NET SDK 10.0
- Flutter SDK
- PostgreSQL (Optional, local test ke liye)

### 1. Server Setup
```bash
cd apps/server
npm install
npm start

