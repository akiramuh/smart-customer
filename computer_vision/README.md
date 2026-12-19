# Smart Customer — Computer Vision

Modul Computer Vision mendeteksi dan melacak orang dari webcam, menghitung pergerakan masuk/keluar melalui virtual line, lalu mengirimkan statistik agregat ke Cloud Firestore.

## Isi folder

- `count_customers.py` — deteksi, tracking, penghitung masuk/keluar, kontrol kamera, dan publikasi data.
- `requirements.txt` — dependency Python.
- Model `yolo26n.pt` tidak disimpan di repository. Ultralytics akan mengunduh model tersebut saat pertama kali dijalankan jika belum tersedia secara lokal.

## Persiapan (Windows PowerShell)

Jalankan dari root repository:

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r .\computer_vision\requirements.txt
```

Jika virtual environment sudah aktif, cukup jalankan instalasi dependency.

## Konfigurasi Firebase

Program menggunakan Firebase Admin SDK untuk menulis statistik agregat ke Firestore dan mengirim notifikasi melalui Firebase Cloud Messaging (FCM).

Simpan service-account JSON di luar repository, misalnya:

```text
$HOME\firebase-keys\smart-customer-ecc66-service-account.json
```

Jangan pernah memasukkan service-account key ke Git. Alternatifnya, gunakan Application Default Credentials (ADC) yang sudah dikonfigurasi pada komputer.

## Penempatan dan kalibrasi kamera eksternal

Untuk pemasangan yang mengikuti referensi people-counting, letakkan kamera **di luar toko**
pada posisi samping/diagonal yang menghadap jalur pintu. Kamera tidak perlu dipasang
tepat di atas pintu atau di dalam toko. Pastikan area ambang pintu terlihat jelas dan
garis hitung tidak terlalu jauh ke trotoar agar orang yang hanya melintas di depan toko
tidak ikut dihitung.

Sistem mendukung webcam/USB camera, file video, serta RTSP/HTTP stream yang dapat
dibuka oleh OpenCV. Untuk stream kamera jaringan, pembukaan dan pembacaan memakai
FFmpeg dengan timeout agar koneksi yang macet dapat dilepas lalu dicoba kembali.
Jika OpenCV tidak menyediakan backend FFmpeg atau properti timeout, stream jaringan
ditolak dengan pesan error; sistem tidak beralih ke pembacaan jaringan tanpa batas waktu.
Simpan URL (termasuk kredensial bila ada) di environment variable, bukan di source code
atau repository:

```powershell
$env:SMART_CUSTOMER_CAMERA_URL = "rtsp://<user>:<password>@<ip-camera>/<stream-path>"
```

Atur garis dalam koordinat relatif terhadap frame (rentang 0 sampai 1). Titik pertama
dan kedua mengikuti posisi visual garis pada gambar; garis boleh horizontal maupun
diagonal. Hanya penyeberangan yang memotong segmen A-B yang dihitung; perpanjangan garis di luar ujung A/B diabaikan. Contoh berikut hanya ilustrasi awal dan wajib dikalibrasi lewat preview:

```powershell
python .\computer_vision\count_customers.py `
  --source "$env:SMART_CUSTOMER_CAMERA_URL" `
  --line-start 0.15,0.64 `
  --line-end 0.86,0.56 `
  --entry-direction positive-to-negative `
  --camera-id "calibration-test" `
  --preview
```

Di preview, garis kuning adalah virtual line, titik A/B menandai urutan garis, dan
titik kuning pada setiap bounding box menunjukkan anchor **bottom-center**. Arah IN
ditentukan oleh `--entry-direction`; jika orang yang masuk justru menambah OUT,
balik nilainya antara `positive-to-negative` dan `negative-to-positive`.

Gunakan `--camera-id` khusus untuk uji kalibrasi agar data pengujian tidak bercampur
dengan statistik kamera produksi. Sesudah koordinat dan arah benar, jalankan tanpa
`--preview` untuk mode operasional (headless). Parameter penting:

- `--line-start X,Y` dan `--line-end X,Y`: dua ujung garis virtual dalam koordinat frame ternormalisasi.
- `--entry-direction`: transisi sisi yang dianggap IN; arah sebaliknya menjadi OUT.
- `--line-deadband-px`: jarak toleransi di sekitar garis untuk mengurangi jitter.
- `--crossing-confirm-frames`: jumlah frame berturut-turut di sisi seberang sebelum crossing dikonfirmasi.
- `--source`: indeks perangkat, path video, atau URL stream. Jika dihilangkan, program memakai `SMART_CUSTOMER_CAMERA_URL` atau `--camera`.
- `--business-timezone`: zona waktu IANA untuk pergantian tanggal bisnis dan `dateKey` (default `Asia/Jakarta`; dapat diatur melalui `SMART_CUSTOMER_TIMEZONE`).
- `--camera-open-timeout-ms` dan `--camera-read-timeout-ms`: batas waktu pembukaan dan pembacaan RTSP/HTTP (default masing-masing 5000 ms).

## Estimasi kategori visual pengunjung (opsional)

YOLO26n tetap hanya mendeteksi orang dan ByteTrack tetap mengelola ID. Estimasi
kategori visual pria/perempuan memakai model klasifikasi gambar Ultralytics terpisah
yang harus dilatih dan dievaluasi menggunakan data yang sesuai dengan sudut kamera
eksternal toko. Bobot model tidak disertakan dalam repository.

Siapkan dataset lokal (jangan commit isinya) dengan struktur:

```text
computer_vision/datasets/visitor_gender/
  train/
    male/
    female/
  val/
    male/
    female/
  test/             # opsional, khusus evaluasi akhir
    male/
    female/
```

Untuk melatih dari bobot klasifikasi ringan:

```powershell
python .\computer_vision\train_visitor_gender.py `
  --data .\computer_vision\datasets\visitor_gender `
  --model yolo26n-cls.pt `
  --epochs 80 `
  --imgsz 224 `
  --batch 32
```

Setelah evaluasi, gunakan file `runs/classify/visitor-gender/weights/best.pt` melalui `--gender-model`.
Pisahkan data train/val/test berdasarkan orang dan sesi rekaman, bukan frame acak dari video
yang sama, agar gambar hampir identik tidak bocor antara train dan test. Pastikan label
kategori berasal dari sumber yang dapat dipertanggungjawabkan dan peserta mengetahui
tujuan pengumpulan gambar. Variasikan jarak, pencahayaan, sudut, pakaian, dan kondisi
pengunjung; laporkan confusion matrix serta precision/recall setiap kelas, bukan hanya
akurasi keseluruhan.

Model klasifikasi wajib memiliki dua nama kelas yang dapat dipetakan ke:
- `male` / `man` / `laki-laki` / `pria`
- `female` / `woman` / `perempuan` / `wanita`

Aktifkan hanya dengan menyediakan bobot lokal:

```powershell
python .\computer_vision\count_customers.py `
  --gender-model ".\computer_vision\models\visitor_gender_classifier.pt" `
  --gender-min-confidence 0.70 `
  --gender-min-observations 3 `
  --gender-sample-interval 6 `
  --preview
```

Jika `--gender-model` tidak diberikan, seluruh pengunjung tetap dihitung pada
kategori `Unknown`; classifier tidak menebak berdasarkan YOLO26n. Kategori dihitung
saat crossing IN terkonfirmasi, bukan untuk setiap frame dan bukan saat OUT.
Hanya penghitung agregat yang disimpan ke SQLite/Firestore; crop, frame, dan hasil
per-ID tidak disimpan atau dikirim.

Istilah pria/perempuan pada fitur ini adalah **estimasi presentasi visual**, bukan
penentuan jenis kelamin biologis atau identitas gender seseorang. Penampilan luar
tidak dapat memastikan hal tersebut. Hasil yang tidak cukup jelas menjadi `Unknown`.
Gunakan hanya rekaman yang pengambilannya sah dan dataset pelatihan/evaluasi dengan
dasar izin yang sesuai. Ukur akurasi per kategori, jumlah Unknown, serta kesalahan
pada kondisi siang/malam, jarak berbeda, pakaian berbeda, dan orang yang berpapasan
sebelum mengaktifkannya untuk operasional.

Field agregat Firestore: `totalMasukLakiLaki`, `totalMasukPerempuan`,
`totalMasukUnknown`, dan `genderClassifierEnabled`. Data lama yang belum memiliki
field kategori dimigrasikan ke `Unknown` agar jumlah kategori tetap sejalan dengan
total masuk.

## Menjalankan

Dari root repository, jalankan:

```powershell
python .\computer_vision\count_customers.py `
  --credentials "$HOME\firebase-keys\smart-customer-ecc66-service-account.json" `
  --project-id "smart-customer-ecc66" `
  --camera-id "minimarket-main" `
  --publish-seconds 15 `
  --snapshot-seconds 60
```

Mode operasional berjalan secara headless: tidak menampilkan jendela video, bounding box, atau mengunggah frame kamera. Hanya statistik agregat yang dikirim ke Firestore.

Untuk debugging lokal, tambahkan `--preview` agar jendela video ditampilkan. Hentikan proses dengan `Ctrl+C`.

Lihat seluruh opsi melalui:

```powershell
python .\computer_vision\count_customers.py --help
```

## Zona waktu dan keandalan kamera

Tanggal bisnis dan pergantian penghitung harian menggunakan `Asia/Jakarta` secara
default, bukan zona waktu komputer. Bila lokasi toko berbeda zona waktu, atur
`--business-timezone` atau environment variable `SMART_CUSTOMER_TIMEZONE` dengan
nama zona waktu IANA, misalnya `Asia/Makassar`. Dependency `tzdata` disediakan agar
database zona waktu tersedia juga pada Windows.

Contoh pengaturan:
```powershell
$env:SMART_CUSTOMER_TIMEZONE = "Asia/Jakarta"
python .\computer_vision\count_customers.py --camera-open-timeout-ms 5000 --camera-read-timeout-ms 5000
```

Jika kamera offline atau heartbeat berhenti, dashboard tetap menampilkan angka
occupancy terakhir untuk referensi, tetapi secara eksplisit menandainya sebagai
catatan terakhir—bukan jumlah pengunjung yang terverifikasi saat ini. Selama kamera
tidak mendeteksi, pengunjung yang masuk/keluar tidak dapat dihitung dan occupancy
perlu direkonsiliasi ketika layanan kembali aktif.

## Ketika internet terputus (offline-first)

Program menyimpan state penghitung dan antrean snapshot historis ke SQLite lokal sebelum mencoba sinkronisasi ke Firestore.

- Lokasi database default: `computer_vision/data/smart_customer_<camera-id>.sqlite3`.
- Lokasi dapat diubah dengan argumen `--local-db`.
- State lokal diperbarui setiap kali garis hitung dilewati; snapshot yang belum tersinkron akan tetap berada di antrean setelah proses dimulai ulang.
- Ketika internet pulih, state terkini dikirim kembali dan maksimal 200 snapshot historis disinkronkan per batch. Timestamp dan ID dokumen stabil dipertahankan selama retry.
- Perintah kamera/kapasitas/alert terakhir yang berhasil dibaca disimpan lokal. Perintah baru dari aplikasi hanya diterima setelah jaringan pulih.
- Jika belum ada database lokal dan program pertama kali dijalankan tanpa internet, ia tidak dapat mengambil state lama dari Firestore dan memulai penghitung dari nol.
- Siapkan dependency, service-account JSON, dan file bobot `yolo26n.pt` sebelum beroperasi offline. Model yang belum pernah diunduh membutuhkan internet pada pemakaian pertama.
- Dashboard Flutter dan pemeriksaan role tetap membutuhkan internet; mode offline yang ditambahkan ini berfokus pada penghitungan lokal dan sinkronisasi data.
- FCM hanya dapat mengirim notifikasi ketika jaringan tersedia.

Uji penyimpanan lokal dari root repository:

```powershell
python -m unittest discover -s computer_vision/tests -v
```

Pengujian tambahan untuk zona waktu bisnis dan timeout kamera jaringan juga dijalankan melalui unit test Python. Pastikan menjalankan `pip install -r computer_vision/requirements.txt` setelah pembaruan dependency agar `tzdata` tersedia pada Windows.

File database, WAL, dan SHM tidak boleh di-commit. Jangan meletakkan database di folder yang disinkronkan ke repository publik.

## Catatan

- Default kamera adalah device index `0`; sumber kamera jaringan dapat diberikan lewat `--source` atau `SMART_CUSTOMER_CAMERA_URL`.
- Default model adalah `yolo26n.pt` (YOLO26n object detection); penghitungan memakai bottom-center bounding box, ID tracking dari ByteTrack, dan virtual line dengan dua titik yang dapat dikalibrasi.
- Default interval heartbeat Firestore adalah 15 detik dan snapshot riwayat 60 detik.
- Gunakan satu proses aktif untuk setiap `cameraId` agar data tidak saling menimpa.
- Akurasi hitungan bergantung pada posisi kamera, pencahayaan, occlusion, dan stabilitas tracking. Lakukan kalibrasi sebelum digunakan operasional.
