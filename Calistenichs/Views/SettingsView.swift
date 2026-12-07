import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var ctx
    @AppStorage("requireVideo") private var requireVideo = true
    @AppStorage("strictGrip") private var strictGrip = true
    @AppStorage("keepVideoDays") private var keepVideoDays = 7
    @State private var exportDoc: BackupDocument?
    @State private var showExport = false
    @State private var showImport = false
    @State private var message: String?

    var body: some View {
        LockReader { status in
            NavigationStack {
                Form {
                    Section {
                        Toggle("Sadece videolu kayıtlar hedefe sayılsın", isOn: $requireVideo)
                        Toggle("Barfiks/chin-up tutuş kontrolü zorunlu", isOn: $strictGrip)
                        Stepper("Videoları \(keepVideoDays) gün sakla", value: $keepVideoDays, in: 1...60)
                    } footer: {
                        if status.isLocked { Text("Kilitliyken bu ayarlar değiştirilemez.").foregroundStyle(.red) }
                    }
                    .disabled(status.isLocked)

                    Section("TikTok / Instagram / YouTube engelleme kurulumu") {
                        Text("""
                        1. Kestirmeler (Shortcuts) uygulamasını aç → alttan 'Otomasyon' → '+' → 'Uygulama'.
                        2. 'Uygulama Seç' → TikTok, Instagram, YouTube'u seç. 'Açıldığında' işaretli olsun. 'Hemen Çalıştır' seç → İleri.
                        3. 'Yeni Boş Otomasyon' → 'Eylem Ekle' → 'Kalistenik' ara → 'Spor kilidi aktif mi' ekle.
                        4. 'Eğer' (If) eylemi ekle: 'Spor kilidi aktif mi' sonucu 'doğru' (true) ise.
                        5. Eğer'in içine 'Uygulamayı Aç' → Kalistenik ekle. Bitti.
                        Artık kilitliyken bu uygulamaları açtığında otomatik buraya atılırsın.
                        """).font(.callout)
                    }

                    Section("Yedekleme") {
                        Button("Yedeği dışa aktar (Dosyalar)") {
                            exportDoc = BackupDocument(data: Backup.export(ctx)); showExport = true
                        }
                        Button("Yedekten geri yükle") { showImport = true }.disabled(status.isLocked)
                        Text("Videolar yedeğe dahil değil. Uygulama içi dosyalar 'Dosyalar > iPhone'umda > Kalistenik' altında da görünür.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .navigationTitle("Ayarlar")
                .fileExporter(isPresented: $showExport, document: exportDoc, contentType: .json,
                              defaultFilename: "kalistenik-yedek-\(Date().formatted(.iso8601.year().month().day()))") { r in
                    if case .failure(let e) = r { message = e.localizedDescription } else { message = "Yedek kaydedildi." }
                }
                .fileImporter(isPresented: $showImport, allowedContentTypes: [.json]) { r in
                    do {
                        let url = try r.get()
                        let ok = url.startAccessingSecurityScopedResource()
                        defer { if ok { url.stopAccessingSecurityScopedResource() } }
                        try Backup.restore(try Data(contentsOf: url), into: ctx)
                        message = "Geri yüklendi."
                    } catch { message = "Hata: \(error.localizedDescription)" }
                }
                .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("Tamam") {} }
            }
        }
    }
}
