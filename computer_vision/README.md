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

## Catatan

- Default kamera adalah device index `0`.
- Default model adalah `yolo26n.pt` (YOLO26n object detection); penghitungan menggunakan titik tengah bounding box dan ID tracking dari ByteTrack.
- Default interval heartbeat Firestore adalah 15 detik dan snapshot riwayat 60 detik.
- Gunakan satu proses aktif untuk setiap `cameraId` agar data tidak saling menimpa.
- Akurasi hitungan bergantung pada posisi kamera, pencahayaan, occlusion, dan stabilitas tracking. Lakukan kalibrasi sebelum digunakan operasional.
