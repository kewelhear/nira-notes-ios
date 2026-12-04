# Nira Notes

iPadOS 17+ ve Apple Pencil için tamamen yerel (**SwiftUI + PencilKit + PDFKit**) not alma, PDF çalışma ve yapay zeka destekli öğrenme uygulaması.

## Özellikler

### Faz 1 — Çekirdek Uygulama ve Bulut Derleme
- **Yerel Kütüphane ve Klasör Sistemi:** `FileManager` (`Documents/NiraNotes`) ve `Codable` JSON indeks dosyası ile kalıcı klasör, favori ve belge yönetimi.
- **Defter Modu (PencilKit):** Sıfır gecikmeli `PKCanvasView`, `PKToolPicker` (kurşun kalem, dolma kalem, teknik kalem, fosforlu kalem, cetvel, kement, silgi ve Apple Pencil çift dokunma), vektör kağıt şablonları (Boş, Çizgili, Kareli, Milimetrik, Noktalı, Cornell), kağıt renkleri (Beyaz, Krem, Siyah, Gri), dikey/yatay sayfa yönü ve çoklu sayfa yönetimi.
- **PDF Modu (PDFKit + PencilKit):** `PDFView` ve `PDFPageOverlayViewProvider` ile sayfa bazlı senkronize `PKCanvasView` katmanı; her sayfanın `PKDrawing.dataRepresentation()` verisi yerel diske otomatik kaydedilir.
- **Sadece Apple Pencil Modu:** Editör araç çubuğundan tek dokunuşla `drawingPolicy = .pencilOnly` açılıp kapatılabilir.
- **Dosyalar Uygulaması Entegrasyonu:** `UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace` ve `com.adobe.pdf` belge tipi desteği ("Nira Notes ile Aç").

### Faz 2 — Uygulama İçi Split View ve Kayıpsız PDF Dışa Aktarma
- **Uygulama İçi Yan Yana Split View:** Tek dokunuşla açılabilen çift panel editör (sol/sağ panelde bağımsız PDF veya Defter açma, sürüklenebilir %30–%70 genişlik ayırıcısı, tek dokunuşla **Yer Değiştir / Swap** ve ikinci paneli kapatma).
- **Akıllı PencilKit Odak Yönetimi:** Tek paylaşımlı `PKToolPicker` (`WorkspaceToolPickerManager`) ile dokunulan veya Apple Pencil ile yazılan panel otomatik odaklanır; her iki panelin kaydırma, yakınlaştırma, geri alma ve otomatik kayıt mekanizmaları birbirinden bağımsız çalışır.
- **Kayıpsız Yüksek Çözünürlüklü PDF Dışa Aktarma:** `UIGraphicsPDFRenderer` ile defter sayfaları (vektör şablon + 3× `PKDrawing`) ve notlu PDF'ler (orijinal vektör `PDFPage` + sayfa boyutu/yönü korunarak 1:1 `PKDrawing` katmanı) tek `.pdf` dosyasına dönüştürülür ve standart iPadOS paylaşım penceresiyle (`UIActivityViewController`) Dosyalar'a kaydedilebilir veya paylaşılabilir.

### Faz 3 — Entegre Gemini AI Asistanı ve Anında Çeviri
- **Güvenli API Anahtarı ve AI Ayarları:** Google AI Studio **Gemini API Key** değeri yalnızca şifreli **iOS Keychain** (`Security`) içinde saklanır. Varsayılan model `gemini-2.5-flash` (özelleştirilebilir) ve **"Bağlantıyı Test Et"** doğrulaması bulunur.
- **Editör İçi Gemini AI Yan Paneli:** Not alma alanını kapatmadan sağdan kayan panelde **"Mevcut Sayfayı Gönder"** (PDF + `PKDrawing` yüksek çözünürlüklü Vision görseli), hızlı eylem butonları (**Sayfayı Özetle**, **El Yazısını Metne Çevir (OCR)**, **Bu Soruyu Adım Adım Açıkla**), okunaklı Markdown yanıtlar ve tek dokunuşla kopyalama.
- **Anında Çeviri (Bölge ve Tüm Sayfa):** Editör araç çubuğundaki **Çevir** menüsüyle parmak/Apple Pencil ile dikdörtgen alan seçerek bölge çevirisi veya tek dokunuşla **"Tüm Sayfayı Çevir"**; akademik ve teknik terimleri koruyan anında çeviri kayan penceresi.
- **Hafif Native Entegrasyon:** Harici SDK bağımlılığı olmadan doğrudan `URLSession` + `Codable` ile Gemini REST API (`generateContent`).

## Otomatik `.ipa` Derleme (GitHub Actions)
`main` dalına her push yapıldığında (veya **Actions → Build Unsigned IPA → Run workflow** ile manuel tetiklendiğinde) `macos-15-intel` üzerinde XcodeGen ile proje üretilir, imzasız Release `.app` derlenir ve `NiraNotes-IPA` (`NiraNotes.ipa`) artifact olarak yüklenir.
