# Installing Geberit Service (Unofficial) on an iPhone

It is **free**. You do **not** need a paid developer account with Apple, an ordinary Apple Account
is enough. The app is not in the App Store, so you install it from a PC or Mac with the free program
[iLoader](https://iloader.app).

In short: sign in, install the app, trust the developer, turn on Developer Mode.

## What you need

- An iPhone with iOS 17 or newer
- A PC or Mac, and a USB cable
- An Apple Account with two-factor authentication
- The app file `GeberitService.ipa` from [the latest release](https://github.com/thotorp/geberit-service-ios/releases/latest)
- [iLoader](https://iloader.app). Download it only from there, or from
  [the project's own page on GitHub](https://github.com/nab138/iloader/releases)
- On Windows: iTunes. iLoader refers to [this edition from Apple](https://apple.co/ms). A Mac does not need it

## 1. Sign in and install the app

1. Open [iLoader](https://iloader.app) and sign in with your Apple Account at the top. You get a code
   on the phone, which you enter.
2. Connect the iPhone to the computer with the cable. Unlock the phone, tap **Trust** when it asks,
   and enter the passcode.
3. Choose the phone under **Devices**. If the list is empty, press **Refresh Devices**.
4. Find **Installers** and press the last button there, **Import IPA**. Do not press SideStore or
   LiveContainer, they are other apps.
5. Choose `GeberitService.ipa`, and wait until iLoader says that the app is installed.

iLoader is made by others, and you enter your password in it. If you do not want to use your
ordinary Apple Account, you can create a separate free one just for this. The phone can stay signed
in with the ordinary one.

## 2. Trust the developer

The developer is you: the app is signed with your own Apple Account.

1. Open **Settings**, and go to **General** and **VPN & Device Management**.
2. Tap your Apple Account under **Developer App**.
3. Tap **Trust**, and confirm. The phone must be online while you do this.

## 3. Turn on Developer Mode

Apple requires this for apps that do not come from the App Store.

1. Open **Settings**, and go to **Privacy & Security**.
2. Scroll all the way down to **Developer Mode**, and turn it on.
3. The phone restarts. Unlock it, tap **Turn On**, and enter the passcode.

Is Developer Mode not there? It normally does not show until the app is installed and the developer
is trusted. Do steps 1 and 2 first.

## 4. Open the app

1. Switch off a proxy if you have one, and close Geberit Home. The toilet can only be
   connected to one thing at a time.
2. Open the app at the toilet, and say yes when it asks for Bluetooth.
3. Tap the toilet in the list.

When you are finished, tap the cross at the top right. The remote control then works again, and you
can switch the proxy back on.

## After seven days

With a free Apple Account the app works for **seven days** at a time. After that it no longer opens.
Do step 1 again with the same Apple Account, and it works for seven new days. You do not have to
turn on Developer Mode again. A free account can have three such apps on the phone at the same time.
Apps that have expired also count, until you delete them.

## If something does not work

| Problem | Try this |
|---|---|
| [iLoader](https://iloader.app) does not find the phone | Unlock the phone, tap Trust, and try another cable. On Windows, iTunes must be installed |
| Import IPA only shows an error | Sign in first, and choose the phone under Devices |
| Signing in fails | Check that two-factor authentication is on, wait a little and try again |
| The phone says that the developer is not trusted | Do step 2 |
| The phone asks for Developer Mode | Do step 3 |
| The app no longer opens | Seven days have passed. Do step 1 again |
| The app does not find the toilet | Switch off the proxy, close Geberit Home, and move closer |
