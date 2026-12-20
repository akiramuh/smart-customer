# Smart Customer

Smart Customer adalah prototipe sistem pemantauan pengunjung minimarket. Aplikasi Flutter menampilkan statistik dari Cloud Firestore, sedangkan program Python menggunakan YOLO dan OpenCV untuk mendeteksi orang, memperkirakan jumlah pengunjung yang masuk/keluar, serta mengirimkan data agregat ke Firestore.

> **Status proyek:** branch `main` sudah memiliki dashboard, riwayat, analitik, log aktivitas, kontrol kamera, serta halaman manajemen pengguna untuk admin. Halaman manajemen pengguna memanggil Cloud Function `manageUsers` di region `asia-southeast2`; halaman tersebut baru berfungsi setelah Cloud Function berhasil di-deploy. Untuk project yang masih menggunakan Firebase **Spark**, kelola akun melalui Firebase Console. Deployment Cloud Functions memerlukan paket **Blaze** dan akun billing tertaut. Perubahan kode tetap perlu diuji di lingkungan lokal dan Firestore Rules harus di-deploy sebelum dipakai.

## Fitur

- Login pengguna melalui Firebase Authentication (Email/Password).
- Preferensi tema mobile: Terang, Gelap, atau Otomatis mengikuti pengaturan tampilan perangkat; pilihan disimpan secara lokal.
- Akses baca Firestore berdasarkan peran pengguna (`admin`, `operator`, atau `viewer`).
- Halaman Manajemen Pengguna untuk admin: membuat akun, mengubah email/nama/role, mengaktifkan/menonaktifkan, dan menghapus akun melalui Cloud Function `manageUsers`.
- Dashboard pengunjung yang membaca data Firestore secara real-time.
- Computer Vision berbasis Ultralytics YOLO, OpenCV, dan ByteTrack.
- Penghitungan masuk, keluar, dan estimasi pengunjung di dalam toko.
- Pengiriman statistik agregat ke Firestore; video dan frame mentah tidak dikirim ke Firestore.
- Riwayat dengan pagination, serta Analitik dengan filter rentang tanggal dan ekspor CSV. Pembacaan Analitik dibatasi maksimal 10.000 dokumen per permintaan; bila terlampaui, aplikasi meminta rentang tanggal dipersempit dan tidak menampilkan ringkasan parsial.
- Log aktivitas append-only untuk perubahan pengaturan, reset occupancy, dan perintah kamera.
- Monitoring browser untuk status aktual kamera/Computer Vision, status perintah kamera, serta heartbeat terakhir.
- Pengaturan peringatan keramaian dari browser yang diteruskan ke proses Python untuk mengaktifkan/menonaktifkan FCM.
- Mode Computer Vision operasional berjalan tanpa jendela preview; preview hanya digunakan saat debugging.
- Mode offline-first pada Computer Vision: state disimpan ke SQLite, snapshot historis masuk antrean lokal, dan Firestore disinkronkan ulang saat koneksi pulih.

## Arsitektur singkat

```text
Kamera
  ↓
Python + OpenCV + YOLO/ByteTrack
  ↓ data agregat
SQLite lokal (state + antrean snapshot)
  ↓ sinkronisasi saat online
Firebase Admin SDK (Python)
  ↓
Cloud Firestore
  ↓ realtime read
Flutter Web / Mobile
  ↕
Firebase Authentication + Firestore Rules
  (login, pembacaan data, dan otorisasi berbasis role)
  ↕ permintaan khusus admin
  Cloud Functions: manageUsers (region asia-southeast2)
  ↓ Firebase Admin SDK
  Firebase Authentication + users collection

Bootstrap admin awal tetap dilakukan melalui Firebase Console. Setelah `manageUsers` dideploy pada Blaze, admin dapat mengelola akun dari aplikasi.
```

Dokumentasi kontrak data Firestore, alur data, dan rancangan endpoint ada di
[docs/RANCANGAN_ENDPOINT_JSON_ALUR_DATA.md](./docs/RANCANGAN_ENDPOINT_JSON_ALUR_DATA.md).
Spesifikasi endpoint konseptual tersedia di
[docs/openapi.yaml](./docs/openapi.yaml).

## Teknologi

- Flutter dan Dart
- Shared Preferences untuk menyimpan preferensi perangkat
- Firebase Authentication
- Cloud Firestore
- Firebase Admin SDK untuk Python
- Firebase Security Rules untuk otorisasi akses Firestore
- Cloud Functions for Firebase (manajemen akun admin; deployment memerlukan Blaze)
- Python, Ultralytics YOLO, OpenCV, dan ByteTrack

## Struktur direktori penting

```text
smart_customer_flutter/
├── computer_vision/
│   ├── count_customers.py
│   ├── requirements.txt
│   └── yolo26n.pt (diunduh otomatis jika belum tersedia)
├── lib/
│   ├── auth/
│   ├── models/
│   ├── screens/
│   ├── services/
│   ├── utils/
│   └── main.dart
├── functions/               # backend callable untuk manajemen pengguna (perlu Blaze untuk deploy)
│   └── src/index.ts
├── test/
├── firebase.json
├── firestore.rules
├── pubspec.yaml
└── README.md
```

## Prasyarat

- Flutter SDK dan Dart yang kompatibel dengan `pubspec.yaml` proyek.
- Python yang kompatibel dengan dependency dalam `computer_vision/requirements.txt`.
- Git.
- Firebase CLI.
- Akun dan proyek Firebase yang memiliki akses ke proyek `smart-customer-ecc66`.
- Webcam yang dapat diakses komputer.
- Untuk Windows yang menggunakan plugin Flutter, aktifkan **Developer Mode** jika Flutter meminta dukungan symbolic link.

## Konfigurasi Firebase

### 1. Konfigurasi Flutter

Repository harus memiliki konfigurasi Firebase Flutter yang sesuai, termasuk `lib/firebase_options.dart` dan konfigurasi platform yang dibutuhkan. Jangan menyalin konfigurasi dari proyek Firebase lain tanpa menyesuaikan proyek.

Pasang dependency Flutter dari root proyek:

```powershell
flutter pub get  # memasang dependency dan memperbarui pubspec.lock
```

### 2. Aktifkan Authentication

Di Firebase Console untuk proyek `smart-customer-ecc66`:

1. Buka **Authentication → Sign-in method**.
2. Aktifkan penyedia **Email/Password**.

Aplikasi tidak menyediakan pendaftaran publik maupun halaman manajemen pengguna. Buat akun dan atur role melalui Firebase Console mengikuti bagian bootstrap di bawah.

### 3. Bootstrap admin dan pengelolaan akun

Aplikasi tidak menyediakan pendaftaran publik. Buat akun administrator pertama melalui **Authentication → Users → Add user**, lalu salin UID akun tersebut. Di Cloud Firestore, buat dokumen `users/{UID}` dengan field:

```json
{
  "role": "admin",
  "disabled": false
}
```

Bootstrap admin awal ini dilakukan melalui Firebase Console karena hanya admin yang boleh memakai endpoint manajemen pengguna.

**Jika project tetap di paket Spark:** pengelolaan akun dilakukan melalui Firebase Console. Untuk setiap akun:

1. Tambahkan akun di **Authentication → Users**.
2. Buat dokumen `users/{UID}` di Firestore.
3. Isi `role` dengan salah satu nilai `admin`, `operator`, atau `viewer`, serta `disabled: false`.
4. Untuk mengubah role, ubah field `role` pada dokumen melalui Console.

Untuk menonaktifkan akun, nonaktifkan akun di Authentication dan set `disabled: true` pada dokumen `users/{UID}`. Untuk menghapus akun, hapus akun di Authentication dan hapus dokumen role terkait di Firestore.

**Jika project menggunakan paket Blaze dan Cloud Functions sudah dideploy:** admin dapat membuka **Pengguna** pada dashboard desktop atau **Akun → Manajemen Pengguna** pada mobile. Halaman ini mendukung daftar akun per 100 akun, pencarian pada akun yang sudah dimuat, pembuatan akun, perubahan email/nama/role, aktivasi/nonaktifkan, dan penghapusan. Backend mencegah admin menonaktifkan/menghapus akunnya sendiri serta mencegah penghapusan atau penurunan role admin terakhir.

### 4. Deploy Firestore Rules

File aturan akses adalah `firestore.rules`. Dari root proyek, jalankan:

```powershell
firebase login
firebase projects:list
flutter pub get
firebase deploy --only firestore:rules --project smart-customer-ecc66
```

Pastikan project yang dipilih adalah `smart-customer-ecc66`. Setelah deploy berhasil, uji akses dengan akun dari setiap role: `admin`, `operator`, dan `viewer`.

Firestore Rules membatasi dokumen `users` agar pengguna hanya dapat membaca dokumen role miliknya sendiri dan tidak dapat mengubah role melalui aplikasi. Pengelolaan akun oleh aplikasi dilakukan melalui Cloud Function tepercaya dengan Firebase Admin SDK, bukan dengan membuka izin tulis dokumen `users` ke client.

### 5. Deploy Cloud Functions (opsional — perlu Blaze)

Cloud Functions for Firebase memerlukan paket Blaze dengan akun Cloud Billing tertaut. Periksa paket dan estimasi biaya terlebih dahulu; no-cost tier untuk pemanggilan tidak menghilangkan kebutuhan billing untuk deployment. Lihat [Firebase Functions FAQ](https://firebase.google.com/docs/functions/faq-and-troubleshooting) dan [Firebase pricing plans](https://firebase.google.com/docs/projects/billing/firebase-pricing-plans).

Jika sudah siap menggunakan Blaze, jalankan dari root repository:

```powershell
npm --prefix functions ci
firebase deploy --only functions:manageUsers --project smart-customer-ecc66
```

Konfigurasi Firebase akan menjalankan ESLint dan TypeScript build sebelum deployment. Pastikan proses deploy selesai dengan sukses dan fungsi `manageUsers` terlihat di Firebase Console pada region `asia-southeast2`. Setelah itu, login sebagai admin untuk menggunakan halaman Manajemen Pengguna.

Sebelum deployment atau setelah mengubah kode fungsi, jalankan integration test lokal dari root repository (butuh Node.js 24 dan Java 25):

```powershell
npm --prefix functions ci
npm --prefix functions run build
npm --prefix firestore-tests ci
npm --prefix firestore-tests run test:manage-users
```

Test ini menyalakan Auth, Firestore, dan Functions Emulator dengan project demo `demo-smart-customer`. Akun, password, dan data yang dibuat hanya berada di emulator; tidak menyentuh project Firebase produksi. CI menjalankan test ini bersama Firestore Rules tests.

Jika project masih Spark atau fungsi belum dideploy, halaman aplikasi akan menampilkan pesan bahwa `manageUsers` belum tersedia; gunakan prosedur Firebase Console pada bagian Spark. Tidak ada fungsi yang dideploy otomatis oleh CI.

### 6. Mengaktifkan push notification pada iOS

Dukungan iOS pada source Flutter sudah disiapkan: aplikasi meminta izin notifikasi melalui Firebase Messaging, berlangganan topic `smart_customer_alerts`, menampilkan notifikasi ketika aplikasi berada di foreground, dan mendaftarkan background message handler. Agar push benar-benar dapat diterima iPhone, konfigurasi Firebase iOS dan Apple Push Notification service (APNs) berikut tetap wajib dilakukan.

**A. Daftarkan aplikasi iOS pada Firebase**

1. Gunakan Mac dengan Xcode dan Apple Developer account yang aktif.
2. Buka target **Runner** di Xcode, tab **Signing & Capabilities**. Ganti Bundle Identifier default repository (`com.example.smartCustomerFlutter`) dengan ID unik milik aplikasi Anda. Gunakan nilai yang sama di seluruh konfigurasi Debug, Profile, Release dan Firebase.
3. Di Firebase Console proyek `smart-customer-ecc66`, tambahkan aplikasi **iOS** dengan Bundle ID tersebut.
4. Dari root repository, pasang FlutterFire CLI dan jalankan konfigurasi:

```bash
dart pub global activate flutterfire_cli
flutterfire configure --project=smart-customer-ecc66 --platforms=android,ios,web
```

5. Pastikan `lib/firebase_options.dart` kini memiliki konfigurasi `TargetPlatform.iOS` (bukan pesan “have not been configured”), dan file `GoogleService-Info.plist` tersedia di `ios/Runner/` serta masuk ke target **Runner** di Xcode. Jangan memakai plist dari aplikasi atau proyek Firebase lain.

**B. Hubungkan APNs ke Firebase Cloud Messaging**

1. Pada Apple Developer account, buka **Certificates, Identifiers & Profiles → Keys**, buat key baru dan aktifkan **Apple Push Notifications service (APNs)**.
2. Unduh file `.p8` dan simpan dengan aman. Catat **Key ID** dan **Team ID**.
3. Di Firebase Console, buka **Project settings → Cloud Messaging → Apple app configuration**, lalu unggah APNs Authentication Key dan isi Key ID serta Team ID.
4. Jangan commit file `.p8`, sertifikat, atau private key ke Git.

**C. Aktifkan capability di Xcode**

Buka `ios/Runner.xcworkspace`, pilih target **Runner → Signing & Capabilities**:

- Tambahkan **Push Notifications**.
- Tambahkan **Background Modes**, lalu centang **Background fetch** dan **Remote notifications**.
- Pastikan Team dan provisioning profile yang dipakai mendukung Push Notifications.
- Biarkan Firebase App Delegate Proxy / method swizzling dalam keadaan default (aktif); jangan menambahkan `FirebaseAppDelegateProxyEnabled = false` ke `Info.plist`.

File `ios/Runner/Info.plist` sudah mendeklarasikan `fetch` dan `remote-notification` pada `UIBackgroundModes`. Target iOS minimum proyek saat ini adalah iOS 15.

**D. Jalankan dan uji di iPhone**

Dari root repository pada Mac:

```bash
flutter pub get
flutter devices
flutter run -d <device-id>
```

Uji setidaknya tiga keadaan: aplikasi terbuka (foreground), aplikasi di background, dan aplikasi ditutup lalu notifikasi diketuk. Notifikasi foreground iOS ditampilkan oleh sistem melalui foreground presentation options; Android tetap memakai local notification. Pengguna dapat mengaktifkan atau menonaktifkan push melalui tab **Akun**.

**Catatan penting:** FCM untuk iOS bergantung pada APNs dan sebaiknya divalidasi pada iPhone fisik dengan provisioning profile yang benar. Source code tidak dapat membuat Apple Developer credentials, mendaftarkan Bundle ID ke Apple, atau mengunggah APNs key ke Firebase. Tanpa langkah A dan B, toggle di aplikasi saja belum membuat iPhone dapat menerima push. Web push belum termasuk dalam perubahan ini.

Dokumentasi resmi:
- [Firebase Flutter setup](https://firebase.google.com/docs/flutter/setup)
- [Firebase Cloud Messaging untuk Flutter](https://firebase.google.com/docs/cloud-messaging/flutter/get-started)
- [Firebase Cloud Messaging untuk platform Apple](https://firebase.google.com/docs/cloud-messaging/ios/get-started)

## Menjalankan Computer Vision

### 1. Siapkan virtual environment dan dependency

Jalankan perintah ini dari root proyek di PowerShell:

```powershell
.\.venv\Scripts\Activate.ps1
python -m pip install -r .\computer_vision\requirements.txt
```

Jika virtual environment belum ada, buat terlebih dahulu:

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r .\computer_vision\requirements.txt
```

### 2. Simpan service account dengan aman

Computer Vision menulis ke Firestore melalui Firebase Admin SDK. Gunakan service account yang memiliki izin data Firestore minimum yang diperlukan. Simpan JSON key di folder lokal yang dilindungi **di luar repository**, misalnya:

```text
C:\Users\<USERNAME>\firebase-keys\smart-customer-ecc66-service-account.json
```

Jangan memasukkan key ini ke Git, ZIP yang dibagikan, screenshot, atau repository publik. `.gitignore` mengecualikan pola file service-account dan environment secrets, tetapi tetap periksa `git status` sebelum commit.

### 3. Jalankan proses operasional (headless)

Jalankan dari root proyek pada terminal pertama. Sesuaikan path key jika disimpan di lokasi berbeda:

```powershell
python .\computer_vision\count_customers.py `
  --credentials "$HOME\firebase-keys\smart-customer-ecc66-service-account.json" `
  --project-id "smart-customer-ecc66" `
  --camera-id "minimarket-main" `
  --publish-seconds 15 `
  --snapshot-seconds 60
```

Mode default adalah **headless**: program tidak menampilkan jendela video/bounding box dan hanya mengirim statistik agregat. Biarkan terminal ini tetap terbuka selama program berjalan. Hentikan dengan `Ctrl+C` di terminal tersebut.

Untuk melihat opsi yang tersedia:

```powershell
python .\computer_vision\count_customers.py --help
```

Opsi `--preview` menampilkan video lokal untuk debugging. Jangan gunakan preview saat menguji mode operasional tanpa tampilan video.

## Menjalankan dashboard Flutter secara bersamaan

**Jangan menjalankan kedua proses di terminal yang sama.** Buka dua terminal VS Code pada root proyek.

**Terminal 1 — Computer Vision:** jalankan perintah headless di bagian sebelumnya dan biarkan tetap hidup.

**Terminal 2 — Flutter Web:** jalankan:

```powershell
flutter run -d chrome
```

Dashboard membaca Firestore dan dapat menampilkan pembaruan ketika proses Python masih berjalan. Jika ingin menghentikan Flutter debug, tekan `q` di terminal Flutter; proses Computer Vision di terminal terpisah tetap berjalan.

## Kontrak data Firestore

### `visitor_activity/current_{cameraId}`

Dokumen kondisi terkini yang diperbarui secara periodik. Field inti yang digunakan Flutter:

| Field | Tipe | Arti |
|---|---|---|
| `timestamp` | Firestore Timestamp | Waktu update terakhir |
| `jumlahDiDalam` | integer | Estimasi pengunjung di dalam |
| `totalMasuk` | integer | Total masuk pada hari lokal yang aktif |
| `totalKeluar` | integer | Total keluar pada hari lokal yang aktif |
| `maxCapacity` | integer | Kapasitas maksimal yang dikonfigurasi |
| `sensorOnline` | boolean | Status loop kamera/CV menurut publisher |
| `cameraId` | string | ID logis kamera |

Dokumen kondisi terkini tidak dipakai sebagai titik riwayat agar tidak menghitung sampel terbaru berulang kali.

### Konsistensi status kepadatan

Dashboard, Riwayat, dan Analitik menggunakan persentase kapasitas yang sama:

| Persentase kapasitas | Status |
|---|---|
| Di bawah 10% | SEPI |
| 10% sampai kurang dari 50% | NORMAL |
| 50% sampai kurang dari 80% | RAMAI |
| 80% atau lebih | SANGAT RAMAI |


### Snapshot historis di `visitor_activity`

Program menambahkan snapshot berkala dengan field agregat yang sama dan `isSnapshot: true`. Secara default interval snapshot adalah 60 detik. Halaman Riwayat dan Analitik menggunakan dokumen snapshot historis yang tersedia; jika proses baru berjalan sebentar, periode historis yang tersedia juga masih pendek.

### `visitor_state/{cameraId}`

Menyimpan state penghitung yang digunakan program Python untuk memulihkan hitungan setelah proses dimulai ulang.

### Batasan saat ini

Desain ini mengasumsikan **satu proses Computer Vision aktif per `cameraId`**. Jangan menjalankan dua proses dengan `--camera-id` yang sama karena keduanya dapat saling menimpa data. Beberapa kamera memerlukan strategi agregasi sebelum angka dapat dianggap sebagai total satu toko.

### Ketahanan saat internet terputus (offline-first)

Computer Vision sekarang menyimpan state penghitung dan antrean snapshot ke SQLite lokal sebelum mencoba menulis ke Firestore. File default berada di `computer_vision/data/smart_customer_<camera-id>.sqlite3`; gunakan `--local-db` untuk memilih lokasi lain. File database dan journal SQLite diabaikan oleh Git.

- Kamera dan inference tetap berjalan saat Firestore tidak dapat diakses, selama komputer, kamera, proses Python, model YOLO, dan service-account credentials tersedia secara lokal.
- Jumlah masuk/keluar dan occupancy disimpan lokal setiap kali ada crossing, sehingga dapat dipulihkan setelah proses Python dimulai ulang.
- Snapshot historis yang belum terkirim disimpan sebagai antrean. Saat koneksi pulih, maksimal 200 snapshot dikirim per batch; timestamp aslinya dipertahankan. ID dokumen tetap digunakan saat retry sehingga penulisan ulang tidak menggandakan snapshot.
- State konfigurasi terakhir dari `visitor_commands/{cameraId}` disimpan lokal. Perintah baru dari aplikasi tidak dapat diterima ketika offline; perintah tersebut baru diproses setelah Python tersambung kembali.
- Dashboard Flutter Web/Mobile dan autentikasi berbasis role tetap memerlukan internet. Pemeriksaan role tidak dilonggarkan agar cache role yang kedaluwarsa tidak membuka akses yang sudah dicabut.
- Pada pemasangan pertama yang belum memiliki database lokal, bila internet mati maka state cloud sebelumnya tidak dapat dipulihkan; penghitung lokal mulai dari nol. Jalankan sekali dengan internet agar state awal tersalin.
- Untuk menjalankan tanpa internet, dependency Python, service-account file, dan bobot model `yolo26n.pt` harus sudah tersedia di komputer. Unduhan model pertama kali memerlukan internet.
- FCM perlu koneksi untuk mengirim notifikasi. Proses Python akan mencoba lagi selama proses tetap berjalan dan kondisi ambang masih terpenuhi.

Uji lokal antrean SQLite:

```powershell
python -m unittest discover -s computer_vision/tests -v
```

Mekanisme ini melindungi data agregat dan snapshot setelah tersimpan ke SQLite. Ia tidak dapat merekonstruksi crossing yang belum sempat diproses kamera, mengatasi mati listrik sebelum commit lokal, atau menjamin hitungan akurat saat kamera/perangkat tidak aktif.

## Kontrol kamera dari aplikasi mobile

Pada layar mobile (lebar kurang dari 600 logical pixel), Dashboard menampilkan kartu **Kontrol Kamera**. Switch mengirim perintah ke dokumen `visitor_commands/minimarket-main`, bukan menulis langsung ke koleksi statistik.

- Field `cameraEnabled: false` meminta proses Python melepas webcam dan menghentikan deteksi sementara.
- Field `cameraEnabled: true` meminta proses Python membuka kembali webcam. Jika perangkat belum tersedia, proses mencoba kembali setiap 3 detik.
- Proses Python harus tetap berjalan agar dapat membaca perintah. Jika program dihentikan dengan `Ctrl+C`, perangkat mobile tidak dapat menyalakan kamera dari jarak jauh.
- Perintah dibaca setiap 1 detik. Status kamera aktual tetap dilaporkan melalui `sensorOnline` pada `visitor_activity/current_{cameraId}`.
- Hanya role `admin` dan `operator` yang dapat mengubah status kamera; role `viewer` hanya dapat melihatnya. Aturan ini ditegakkan oleh Firestore Rules, bukan hanya oleh tampilan switch.
- Instalasi lama yang belum memiliki field `cameraEnabled` tetap dianggap aktif secara default. Jika proses Python gagal membaca perintah saat startup, kamera tidak dibuka sampai pembacaan perintah berhasil.

## Pemeriksaan dan build

Dari root proyek Flutter:

```powershell
flutter analyze --no-fatal-infos
flutter test
flutter build web
```

Opsi `--no-fatal-infos` mengizinkan lint informasional (misalnya saran gaya/deprecation) agar tidak menggagalkan pemeriksaan. Warning dan error analyzer tetap menggagalkan perintah.

Untuk memeriksa sintaks skrip Python:

```powershell
python -m py_compile .\computer_vision\count_customers.py
```

Build web lokal menghasilkan file di `build/web`; perintah ini belum memublikasikan aplikasi ke hosting.

## Privasi dan keamanan

- Jangan unggah service-account JSON, private key, token, password, atau file `.env` berisi rahasia.
- Flutter client hanya boleh mendapat akses sesuai role dan Firestore Rules.
- Service account Python adalah kredensial server tepercaya; Admin SDK tidak dibatasi oleh Firestore client rules. Lindungi key dan berikan IAM minimal.
- Simpan agregat pengunjung saja; jangan menulis frame atau video mentah ke Firestore.
- Uji akses yang ditolak (pengguna tidak login/tidak punya role) sebelum menyatakan keamanan siap produksi.

## Status dan pekerjaan lanjutan

Fitur ekspor CSV, log aktivitas, monitoring kamera, kontrol peringatan, dan halaman manajemen akun sudah tersedia di source code. **Halaman manajemen akun belum dapat beroperasi sampai `manageUsers` dideploy ke Firebase.** Pada paket Spark, gunakan Firebase Console. Firestore Rules, dependency Flutter, dan skrip Python tetap harus disiapkan pada lingkungan pengembang; uji lapangan kamera serta pemutusan/pemulihan jaringan tetap diperlukan.

Status CI terbaru dapat diperiksa pada tab [GitHub Actions](https://github.com/akiramuh/smart-customer/actions). CI mencakup analisis dan widget test Flutter, tetapi tidak menggantikan build web lokal, deploy Firestore Rules, uji akses role, uji koneksi terputus/pemulihan, maupun validasi akurasi dan kalibrasi kamera.
