/* Firebase Cloud Messaging worker for Hapn. Kept under /fcm/ so it cannot
   take control of pages or replace the OneSignal worker registered at /. */
importScripts("https://www.gstatic.com/firebasejs/13.4.0/firebase-app-compat.js");
importScripts("https://www.gstatic.com/firebasejs/13.4.0/firebase-messaging-compat.js");

firebase.initializeApp({
  apiKey: "AIzaSyCNb0PlfSKGmVFI8ddEPZ2zTMtOgo68V_E",
  authDomain: "hapn-36557.firebaseapp.com",
  projectId: "hapn-36557",
  storageBucket: "hapn-36557.firebasestorage.app",
  messagingSenderId: "361525231901",
  appId: "1:361525231901:web:1a035182e1d2e0c6c721f4"
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage((payload) => {
  const notification = payload && payload.notification ? payload.notification : {};
  const title = notification.title || "Hapn update";
  const options = {
    body: notification.body || "You have a new update on Hapn.",
    icon: "https://hapn.info/assets/images/hapn-icon.png",
    badge: "https://hapn.info/assets/images/hapn-icon.png",
    data: { url: payload && payload.fcmOptions && payload.fcmOptions.link || "https://hapn.info/" }
  };
  self.registration.showNotification(title, options);
});

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const raw = event.notification.data && event.notification.data.url || "https://hapn.info/";
  let target = "https://hapn.info/";
  try {
    const parsed = new URL(raw);
    if (parsed.origin === "https://hapn.info" || parsed.origin === "https://www.hapn.info") target = parsed.href;
  } catch (_) {}
  event.waitUntil(clients.openWindow(target));
});
