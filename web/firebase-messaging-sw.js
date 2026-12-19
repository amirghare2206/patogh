// Patogh Firebase Messaging service worker.
// The deploy workflow generates firebase-config.js from GitHub Actions secrets.
// If those public web config values are absent, this worker remains inert.
importScripts("https://www.gstatic.com/firebasejs/10.14.1/firebase-app-compat.js");
importScripts("https://www.gstatic.com/firebasejs/10.14.1/firebase-messaging-compat.js");

try {
  importScripts("firebase-config.js");
} catch (error) {
  console.warn("Patogh web push config is not installed.", error);
}

if (self.PATOGH_FIREBASE_CONFIG && self.PATOGH_FIREBASE_CONFIG.projectId) {
  firebase.initializeApp(self.PATOGH_FIREBASE_CONFIG);
  firebase.messaging();
}

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const target = event.notification?.data?.url || self.registration.scope;
  event.waitUntil((async () => {
    const windows = await clients.matchAll({ type: "window", includeUncontrolled: true });
    for (const client of windows) {
      if ("focus" in client) {
        await client.focus();
        if ("navigate" in client && target) await client.navigate(target);
        return;
      }
    }
    await clients.openWindow(target);
  })());
});
