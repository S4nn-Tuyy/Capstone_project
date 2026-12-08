# Wesbar — M0, M1 Panic Button, Broadcast, dan Tiket (Flutter)

Aplikasi berfokus pada RW 5; alamat warga ditautkan ke jalan, RT, dan RW 05. PB-01 mencakup pengelolaan nama dan alamat warga oleh pengurus RT di wilayahnya atau admin; perubahan dicatat tanpa menyalin nama/alamat ke detail audit. Migrasi `0013_profile_management.sql` menambahkan izin database dan audit untuk fitur ini, sedangkan `0014_rw5_scope.sql` menautkan seluruh RT ke RW 5. M0 mencakup autentikasi email/kata sandi, pendaftaran dengan persetujuan, dan verifikasi RT. M1 mencakup countdown 3 detik, mode latihan, pembuatan insiden, antrean lokal/retry, inbox penerima, respons, status penanganan, kontak darurat, Realtime in-app, dan eskalasi best-effort setelah 60 detik. Broadcast mencakup inbox, status baca, dan penerbitan langsung untuk pengurus RT/RW/admin. PB-05 memungkinkan warga membuat tiket fasilitas, keamanan, hewan, atau listrik dan melampirkan foto opsional. Push web FCM opsional disiapkan untuk alert darurat dan pengumuman setelah konfigurasi Firebase; Realtime tetap aktif sebagai kanal in-app. Push bukan kanal keselamatan yang terjamin, dan SMS belum tersedia. Flutter 3.47.9/Dart 3.13.7 tersedia di `D:\DevTools\flutter`; cache Flutter dan Pub diarahkan ke `D:\DevTools`; Android SDK dikonfigurasi di `D:\android\sedek`.

Migrasi `0001` s.d. `0024` sudah diterapkan ke proyek Supabase demo tertaut. Edge Function `broadcast-publish` sudah dideploy. Jangan menaruh service-role key di aplikasi.

## Prasyarat

- Flutter SDK berada di `D:\\DevTools\\flutter`; Pub cache dan Temp berada di `D:\\DevTools`. Folder proyek, `.dart_tool`, dan build Web juga berada di drive `D:`. Platform Android/Web sudah digenerasikan. Android SDK berada di `D:\\android\\sedek`; platform SDK 35/36 dan NDK 28.2.13676358 telah terpasang.
- Migrasi `0001` s.d. `0024` sudah diterapkan ke proyek Supabase demo tertaut. Seed demo membuat RT `DEMO-01` di RW 5. Edge Function `panic-create` serta `broadcast-publish` sudah dideploy. Data demo melalui `supabase/seed.sql`: RT `DEMO-01`, jalan `Jalan Contoh`, rumah `01`–`03`. Satu akun pengurus demo sudah diprovisikan menjadi `pengurus_rt/terverifikasi`; jangan simpan email/password akun tersebut di repository.
- Untuk uji end-to-end M1, buat akun warga kedua dengan email yang bisa Anda akses, daftarkan pada rumah `02`, lalu setujui dari akun pengurus. Setelah itu gunakan dua sesi/browser berbeda: warga untuk mengirim alert dan pengurus untuk menerima/mengubah status. Titik koordinat unit dummy masih null, sehingga RPC mengirim alert ke warga terverifikasi satu RT sebagai fallback radius.
- Jika konfirmasi email aktif di Supabase Auth, warga mengonfirmasi email sebelum bisa masuk dan mengisi profil. Batas pengiriman email paket gratis perlu dicek sebelum pilot.
- Form meminta persetujuan penggunaan email sebelum membuat akun dan persetujuan data warga saat mengisi profil. **Sebelum memakai data warga sungguhan**, problem owner perlu menyetujui kebijakan privasi yang menjelaskan pengelola, tujuan, akses, retensi, dan hak warga; teks singkat pada checkbox belum menggantikan kebijakan tersebut.

## Menjalankan

**Cara paling mudah di Windows:** klik dua kali `run_demo.bat` di folder `mobile/`. Skrip memakai `D:\\DevTools\\flutter` dan mengarahkan cache/temp ke `D:`; mengambil dependency bila belum ada, lalu membuka Chrome. Hentikan app dengan `Ctrl+C` pada jendela terminal. Skrip memuat Supabase URL dan publishable key proyek demo; key tersebut public client config, bukan rahasia admin. Jangan menggantinya dengan `service_role`. Variabel user `PUB_CACHE`, `TEMP`, dan `TMP` juga diarahkan ke `D:\\DevTools`; terminal/aplikasi yang sudah terbuka perlu dibuka ulang agar mewarisi nilai tersebut.

Alternatif manual dari `mobile/`: jalankan `D:\\DevTools\\flutter\\bin\\flutter.bat pub get`, lalu `D:\\DevTools\\flutter\\bin\\flutter.bat test`. Jalankan build Web dengan `D:\\DevTools\\flutter\\bin\\flutter.bat build web`. Untuk Android, SDK berada di `D:\\android\\sedek`; sertakan `--dart-define` untuk konfigurasi Supabase demo saat build/run. Emulator harus aktif untuk menjalankan aplikasi langsung di perangkat.

Gunakan URL proyek dan **anon/publishable key** saja; nilai ini bukan `service_role` key. **Jangan pernah** menaruh `service_role` key di Flutter atau menyimpan kredensial pribadi dalam repository.

Alur demo: daftar akun warga kedua → konfirmasi email bila diminta → isi RT `DEMO-01`, jalan `Jalan Contoh`, rumah `02` → akun menunggu → pengurus menyetujui → warga keluar/masuk kembali. Warga lalu mencoba countdown Panic Button dalam mode latihan terlebih dahulu; matikan mode latihan untuk membuat insiden nyata pada project demo. Pengurus membuka **Insiden darurat** untuk merespons, menandai ditangani, lalu selesai. Tunggu 60 detik tanpa memilih “Saya menuju” untuk menguji penanda eskalasi.

## Tiket warga (PB-05)

Warga terverifikasi membuka **Tiket layanan** dari layar Panic Button, melihat tiket miliknya, lalu membuat tiket dengan kategori dan deskripsi. Foto bukti bersifat opsional, maksimal 5 MB, dan format JPG/PNG/WebP; foto disimpan privat dan tautan tampil hanya untuk pelapor serta pengurus RT/RW sesuai wilayah. Tenggat respons maksimal 48 jam kalender PB-06 (dapat lebih cepat bila aturan kategori/prioritas diisi); tenggat penyelesaian tetap kosong bila aturannya belum disepakati. Detail tiket warga menampilkan tenggat yang tersimpan di database; nilai kosong ditampilkan sebagai “Tenggat belum ditetapkan”.

Migrasi `0015_ticket_submission.sql` sampai `0018_ticket_response_deadline_backfill.sql` sudah aktif pada project demo. `0017_ticket_response_sla.sql` menetapkan respons maksimal 48 jam kalender dan eskalasi otomatis setelah 96 jam tanpa respons; `0018` mengisi tenggat tiket lama. Karena `sla_aturan` masih kosong, tenggat penyelesaian tetap `NULL`. Terapkan migrasi secara berurutan pada environment Supabase lain sebelum menguji fitur di sana.

## Penanganan tiket pengurus (PB-06)

Pengurus RT membuka **Kelola tiket layanan** dari dashboard verifikasi warga. Pengurus RW dan admin membuka **Kelola tiket wilayah** dari inbox insiden. Daftar mengikuti RLS Supabase; RT hanya mengelola tiket RT sendiri, sedangkan RW/admin mengelola tiket sesuai aksesnya. Status dikelola berurutan: `baru` → `ditugaskan` → `diproses` → `selesai` → `ditutup`. Tenggat respons dihitung 48 jam kalender; setelah lewat, tiket ditandai **Terlambat respons**. Jika tiket masih `baru` tanpa respons setelah 96 jam, Supabase Cron mengeskalasinya otomatis ke RW setiap lima menit dan mencatat alasan sistem di `tiket_riwayat`. Tiket tetap terbuka sampai ditangani. Eskalasi manual RT juga memerlukan alasan. `direspons_at` mencatat respons pertama; tenggat penyelesaian tetap menunggu aturan SLA yang disepakati.

Admin terverifikasi dapat membuka **Atur SLA tiket** dari inbox insiden untuk mengelola aturan berdasarkan kategori, prioritas, dan level. Masukkan hanya target yang sudah disepakati; tidak ada nilai SLA bawaan yang dikarang. Target respons dibatasi maksimal 2.880 menit (48 jam). Aturan diterapkan saat tenggat tiket dihitung; menyimpan atau mengubah aturan tidak menghitung ulang tenggat yang sudah tersimpan pada tiket lama.

## Undangan QR tamu

Warga terverifikasi dapat membuat undangan dengan nama tamu dan rentang waktu, menampilkan QR, atau membatalkan undangan. Security memindai QR saat tamu masuk; satu QR dapat dipindai berulang sampai kedaluwarsa/dibatalkan. Alur QR tidak memindai saat keluar, jadi waktu keluar QR tidak dicatat. Validasi wajib online dan gagal tertutup saat koneksi tidak tersedia. Token QR hanya berisi UUID acak; jangan memasukkan data pribadi ke QR.

`mobile_scanner` mengakses kamera dan `qr_flutter` menampilkan QR. Untuk uji gerbang, gunakan akun security terverifikasi pada perangkat Android dengan kamera. Migrasi `0022_guest_qr_reentry.sql` menambahkan validasi QR, `0023_manual_guest_log.sql` menambahkan pencatatan manual PB-08, dan `0024_manual_guest_retention.sql` menerapkan retensi PB-09. Ketiga migrasi sudah diterapkan ke Supabase demo tertaut, tetapi belum ke project production terpisah. Penghuni perlu menampilkan QR dari perangkatnya atau membagikan tangkapan layar kepada tamu; pengiriman WhatsApp langsung belum tersedia.

## Pencatatan tamu manual (PB-08)

Security dapat mencatat kunjungan non-QR dengan nama, nomor HP, plat kendaraan, tujuan rumah, keputusan akses, serta waktu masuk/keluar. HP dan plat dipisahkan ke tabel `log_gerbang_data_tamu`, yang hanya dapat dibaca security/admin; warga dan pengurus RT/RW tidak mendapat detail tersebut. Pencatatan dan waktu keluar dilakukan lewat RPC terotorisasi, bukan DML langsung dari aplikasi. Penolakan akses tidak memiliki waktu masuk/keluar; waktu keluar hanya dapat dicatat untuk kunjungan yang diizinkan.

UI, gateway, dan test PB-08 tersedia di kode Flutter. Log manual menaruh HP/plat di tabel terpisah yang hanya dapat dibaca security/admin; akses tulis langsung ke tabel log dicabut dan semua penulisan melalui RPC. PB-09: seluruh log manual, termasuk nama, tujuan, keputusan, waktu, HP, dan plat, dihapus setelah berumur 90 hari. Migrasi `0024_manual_guest_retention.sql` menjadwalkan penghapusan harian pukul 02.00 waktu database; log QR tidak ikut dihapus. Migrasi `0022`–`0024` sudah diterapkan ke Supabase demo tertaut; test lokal PB-08 (34 assertion) dan PB-09 (11 assertion) lulus. `run_demo.bat` membuka Flutter lokal dan mengarah ke Supabase demo; jangan gunakan `service_role` key di aplikasi.

## Broadcast

Pengurus RT dapat mengirim pengumuman langsung ke RT sendiri. Pengurus RW dan admin dapat mengirim ke semua akun terverifikasi, satu RT, atau satu peran. Penerima membuka ikon **Pengumuman**, membaca detail, dan status baca dicatat; pengirim melihat tab **Terkirim**. Pengiriman langsung dibuat bersama daftar penerimanya oleh RPC tepercaya, bukan dari klien.

Untuk backend environment lain yang sudah tertaut, dari root proyek jalankan `supabase db push --linked`, lalu `supabase functions deploy broadcast-publish --use-api`. Jalankan migrasi dan deploy function sebelum mencoba fitur pada app. Fungsi memakai secret `SUPABASE_SERVICE_ROLE_KEY` di Edge Function Supabase; jangan pernah menyalinnya ke Flutter atau repository.

Notifikasi Panic Button, Broadcast, pembaruan tiket, dan perubahan kontak darurat tetap memakai **in-app Supabase Realtime**; penerima perlu membuka aplikasi dan online untuk melihat pembaruan in-app. Jika FCM dikonfigurasi, push web best-effort dikirim untuk Panic Button non-latihan dan Broadcast; pembaruan tiket/kontak darurat belum mengirim push. Migrasi `0019_ticket_realtime.sql` dan `0020_emergency_contact_realtime.sql` sudah diterapkan ke demo. Push dapat terlambat, tidak terkirim, atau diblokir oleh browser; jangan mengandalkannya sebagai kanal keselamatan tunggal atau pengganti prosedur darurat. SMS belum tersedia. Eskalasi Panic memakai background task Edge Function best-effort untuk percobaan cepat dan job `pg_cron` `wesbar-panic-auto-escalation` yang aktif sebagai fallback durabel tiap menit. Ambang tetap minimal 60 detik; karena granularitas jadwal, fallback bisa berjalan hingga sekitar dua menit setelah alert dibuat. Eskalasi bukan satu-satunya kanal keselamatan. Pengurus RT dapat menambah, mengubah, dan menonaktifkan kontak darurat RT dari dashboard; data kontak nyata harus dikonfirmasi sebelum tombol telepon digunakan. Rate limit Panic Button adalah maksimal tiga alert per warga dalam lima menit. Offline retry menyimpan UUID permintaan dan jenis insiden saja di storage perangkat; retry berjalan saat aplikasi kembali online/aktif.

## Demo Web melalui GitHub Pages

Workflow `.github/workflows/deploy-web.yml` membangun Flutter Web di setiap perubahan pada `main` dan menerbitkannya lewat GitHub Pages. Alamat yang diharapkan untuk repository ini adalah `https://s4nn-tuyy.github.io/Capstone_project/`; link baru aktif setelah deployment GitHub Actions berhasil.

Sebelum menjalankan workflow:

1. Di repository GitHub, buka **Settings → Pages** dan pilih **GitHub Actions** sebagai sumber deployment.
2. Buka **Settings → Secrets and variables → Actions → Variables**, lalu tambahkan `SUPABASE_URL` dan `SUPABASE_ANON_KEY` dari project **demo**. Publishable/anon key memang dapat dilihat pengguna browser; jangan pernah memakai `service_role`.
3. Di Supabase **Authentication → URL Configuration**, set Site URL ke alamat Pages di atas dan tambahkan alamat tersebut ke daftar Redirect URLs (gunakan pola `https://s4nn-tuyy.github.io/Capstone_project/**` untuk rute di bawah path project).
4. Push workflow ini ke branch `main`, atau jalankan **Actions → Deploy Flutter Web Demo → Run workflow**. Setelah status job hijau, buka URL dari output deployment.

Link ini mengarah ke Supabase demo, bukan project production. Gunakan hanya akun dan data demo. Jika repository privat dan paket GitHub tidak mengizinkan Pages publik, deploy artifact yang sama ke hosting publik lain seperti Cloudflare Pages atau Netlify.

## Push notification web (Firebase Cloud Messaging)

Push FCM web hanya aktif setelah Firebase, GitHub Actions, dan Supabase dikonfigurasi. Tanpa konfigurasi Firebase lengkap, aplikasi tetap dapat dibangun dan memakai Supabase Realtime, tetapi tombol opt-in push tidak ditampilkan. Push best-effort dikirim untuk Panic Button non-latihan, pengumuman, dan aksi tiket dari aplikasi: tiket baru ke pengurus RT, perubahan status atau eskalasi manual ke pelapor, serta eskalasi manual ke pengurus RW/admin. Eskalasi otomatis SLA dan perubahan kontak darurat tetap in-app saja.

### 1. Siapkan Firebase Web App

1. Buat atau pilih project di [Firebase Console](https://console.firebase.google.com/), lalu tambahkan aplikasi **Web** (ikon `</>`). Catat `apiKey`, `appId`, `messagingSenderId`, dan `projectId` dari Firebase project settings → General → Your apps.
2. Di project settings → **Cloud Messaging**, aktifkan Cloud Messaging API jika belum aktif. Di bagian **Web Push certificates**, pilih **Generate key pair** dan catat public key VAPID.
3. Di **Google Cloud Console → IAM**, siapkan service account khusus untuk pengiriman push dan beri role **Firebase Cloud Messaging API Admin** (`roles/firebasecloudmessaging.admin`) pada project Firebase tersebut. Buat/download private key JSON untuk service account itu. Simpan file dengan aman; private key tidak boleh masuk ke repository atau aplikasi Flutter.

Empat nilai dari konfigurasi Web App dan public VAPID key bukan rahasia server. Tambahkan semuanya di repository GitHub → **Settings → Secrets and variables → Actions → Variables**:

- `FIREBASE_API_KEY`
- `FIREBASE_APP_ID`
- `FIREBASE_MESSAGING_SENDER_ID`
- `FIREBASE_PROJECT_ID`
- `FIREBASE_VAPID_KEY`

Workflow membuat `firebase-messaging-sw.js` di folder Web saat build jika kelima variable tersedia. Tidak perlu menambahkan file worker secara manual. Jangan menyimpan private key service account di GitHub Variables atau `--dart-define`.

### 2. Simpan kredensial server di Supabase

Di Supabase Dashboard untuk project yang sama dengan aplikasi, buka **Edge Functions → Secrets** dan tambahkan:

- Name: `FIREBASE_SERVICE_ACCOUNT_JSON`
- Value: seluruh isi service-account JSON (boleh satu baris/compact JSON)

Secret ini hanya dibaca Edge Function dan dipakai untuk memperoleh OAuth token FCM. Jangan tempelkan nilainya ke chat, commit, Flutter, README, atau GitHub. `WESBAR_WEB_URL` opsional; bila URL hosting berbeda, atur nilainya ke URL HTTPS aplikasi yang akan dibuka saat notifikasi diklik. Default-nya adalah URL GitHub Pages demo di atas.

Deploy ulang ketiga Edge Function dari root repository setelah secret tersedia:

```powershell
supabase functions deploy panic-create --use-api
supabase functions deploy broadcast-publish --use-api
supabase functions deploy ticket-notify --use-api
```

Pastikan migrasi Supabase yang membuat tabel `fcm_token`, `0025_ticket_push_attempts.sql`, dan `0026_fcm_token_registration.sql` sudah diterapkan. Aplikasi menyimpan Firebase Installation ID (FID) lewat RPC `register_fcm_token` setelah pengguna terverifikasi memilih **Aktifkan notifikasi**. RPC mengalihkan FID browser yang sama ke profil aktif saat akun berganti; klien tidak menulis langsung ke tabel. Izin browser ditanyakan saat opt-in, bukan saat membuka halaman.

### 3. Build dan uji

1. Jalankan ulang workflow **Actions → Deploy Flutter Web Demo → Run workflow** setelah lima GitHub Variables diisi, lalu tunggu deployment berhasil.
2. Buka URL melalui HTTPS pada browser yang mendukung Web Push, masuk dengan akun demo terverifikasi, lalu aktifkan notifikasi dari tab **Profil** (warga) atau tombol pada inbox pengurus. Izinkan notifikasi di browser.
3. Dengan akun pengurus, kirim pengumuman non-darurat yang mencakup akun penerima tersebut. Uji buat tiket sebagai warga (push ke pengurus RT), lalu ubah status atau eskalasi secara manual (push ke pelapor dan, saat eskalasi, pengurus RW/admin). Untuk uji Panic Button, jangan membuat insiden nyata—mode latihan memang tidak mengirim push. Uji saat tab Wesbar tidak aktif/tertutup; jika perlu, cek izin notifikasi browser dan row `fcm_token` milik akun di Supabase.
4. Untuk iPhone/iPad, Web Push memerlukan aplikasi web ditambahkan ke Home Screen pada versi iOS/iPadOS yang mendukungnya; HTTPS saja tidak cukup.

Push bersifat best-effort dan bergantung pada browser, izin pengguna, jaringan, serta layanan Firebase. Realtime in-app tetap dipertahankan, dan push/SMS tidak boleh dianggap sebagai jalur tunggal untuk keadaan darurat. Rujukan: [FCM JavaScript client](https://firebase.google.com/docs/cloud-messaging/js/client), [FCM HTTP v1 authorization](https://firebase.google.com/docs/cloud-messaging/send/v1-api), dan [FCM access control](https://firebase.google.com/docs/cloud-messaging/control-access).
