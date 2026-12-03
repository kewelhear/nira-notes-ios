# Nira Notes

iPadOS 17+ ve Apple Pencil için tamamen yerel (**SwiftUI + PencilKit + PDFKit**) not alma ve PDF çalışma uygulaması.

## Özellikler (Faz 1)
- **Yerel Kütüphane ve Klasör Sistemi:** `FileManager` (`Documents/NiraNotes`) ve `Codable` JSON indeks dosyası ile kalıcı klasör, favori ve belge yönetimi.
- **Defter Modu (PencilKit):** Sıfır gecikmeli `PKCanvasView`, `PKToolPicker` (kurşun kalem, dolma kalem, teknik kalem, fosforlu kalem, cetvel, kement, silgi ve Apple Pencil çift dokunma), vektör kağıt şablonları (Boş, Çizgili, Kareli, Milimetrik, Noktalı, Cornell), kağıt renkleri (Beyaz, Krem, Siyah, Gri), dikey/yatay sayfa yönü ve çoklu sayfa yönetimi.
- **PDF Modu (PDFKit + PencilKit):** `PDFView` ve `PDFPageOverlayViewProvider` ile sayfa bazlı senkronize `PKCanvasView` katmanı; her sayfanın `PKDrawing.dataRepresentation()` verisi yerel diske otomatik kaydedilir.
- **Sadece Apple Pencil Modu:** Editör araç çubuğundan tek dokunuşla `drawingPolicy = .pencilOnly` açılıp kapatılabilir.
- **Dosyalar Uygulaması Entegrasyonu:** `UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace` ve `com.adobe.pdf` belge tipi desteği ("Nira Notes ile Aç").

## Otomatik `.ipa` Derleme (GitHub Actions)
`main` dalına her push yapıldığında (veya **Actions → Build Unsigned IPA → Run workflow** ile manuel tetiklendiğinde) `macos-latest` üzerinde XcodeGen ile proje üretilir, imzasız Release `.app` derlenir ve `NiraNotes-IPA` (`NiraNotes.ipa`) artifact olarak yüklenir.
