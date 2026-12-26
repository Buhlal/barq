import SwiftUI
import PhotosUI

struct ContentView: View {
    @StateObject private var client = BarqClient()
    @State private var username = ""
    @State private var displayName = ""
    @State private var password = ""
    @State private var isRegister = false
    @State private var selectedItem: BarqTransfer?
    @State private var selectedQuality = "original"
    @State private var pickedPhoto: PhotosPickerItem?

    private let bg = Color(red: 0.03, green: 0.02, blue: 0.07)
    private let violet = Color(red: 0.55, green: 0.36, blue: 0.96)
    private let qualities = ["original", "4k", "1080p", "720p", "480p", "compact"]

    var body: some View {
        ZStack {
            bg.ignoresSafeArea()
            if client.token.isEmpty {
                authView
            } else {
                mainTabs
            }
        }
        .sheet(item: $selectedItem) { item in
            downloadSheet(for: item)
        }
    }

    private var authView: some View {
        VStack(spacing: 18) {
            Image(systemName: "bolt.fill")
                .font(.system(size: 46))
                .foregroundStyle(LinearGradient(colors: [violet, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
            Text("برق Barq")
                .font(.largeTitle.bold())
            Text("نقل المقاطع والصور بين البيسي والايفون")
                .font(.subheadline)
                .foregroundColor(.secondary)

            Picker("", selection: $isRegister) {
                Text("تسجيل الدخول").tag(false)
                Text("حساب جديد").tag(true)
            }
            .pickerStyle(.segmented)

            TextField("رابط البيسي", text: $client.serverUrl)
                .textFieldStyle(.roundedBorder)
            TextField("اسم المستخدم", text: $username)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
            if isRegister {
                TextField("الاسم الظاهر", text: $displayName)
                    .textFieldStyle(.roundedBorder)
            }
            SecureField("كلمة المرور", text: $password)
                .textFieldStyle(.roundedBorder)

            if !client.statusMessage.isEmpty {
                Text(client.statusMessage)
                    .font(.caption)
                    .foregroundColor(.purple)
            }

            Button {
                Task { await client.auth(username: username, password: password, displayName: displayName, isRegister: isRegister) }
            } label: {
                Text(isRegister ? "إنشاء الحساب والدخول" : "دخول إلى برق")
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(violet)
                    .foregroundColor(.white)
                    .cornerRadius(14)
            }

            Spacer()
            Text("56r & buhlal • صنع إماراتي")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
        .padding(24)
    }

    private var mainTabs: some View {
        TabView {
            inboxTab
                .tabItem { Label("الاستلام", systemImage: "tray.and.arrow.down.fill") }
            sendTab
                .tabItem { Label("إرسال للبيسي", systemImage: "bolt.fill") }
            accountTab
                .tabItem { Label("حسابي", systemImage: "person.crop.circle.fill") }
        }
        .tint(violet)
        .task { await client.fetchTransfers() }
    }

    private var inboxTab: some View {
        NavigationStack {
            List(client.transfers) { item in
                HStack {
                    Image(systemName: item.mediaKind == "video" ? "video.fill" : (item.mediaKind == "photo" ? "photo.fill" : "doc.fill"))
                        .foregroundColor(violet)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.fileName).font(.headline).lineLimit(1)
                        Text(ByteCountFormatter.string(fromByteCount: item.sizeBytes, countStyle: .file))
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("تنزيل") { selectedItem = item }
                        .buttonStyle(.borderedProminent)
                        .tint(violet)
                }
            }
            .navigationTitle("برق • الاستلام")
            .refreshable { await client.fetchTransfers() }
        }
    }

    private var sendTab: some View {
        VStack(spacing: 20) {
            Text("إرسال من الايفون للبيسي")
                .font(.title2.bold())
            PhotosPicker(selection: $pickedPhoto, matching: .any(of: [.images, .videos])) {
                Label("اختر صورة أو مقطع من الألبوم", systemImage: "photo.on.rectangle.angled")
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(violet)
                    .foregroundColor(.white)
                    .cornerRadius(14)
            }
            .onChange(of: pickedPhoto) { newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self) {
                        await client.uploadData(data: data, fileName: "iphone_media_\(Int(Date().timeIntervalSince1970)).mp4", mimeType: "video/mp4", quality: "original")
                    }
                }
            }

            if !client.statusMessage.isEmpty {
                Text(client.statusMessage)
                    .font(.subheadline)
                    .foregroundColor(.purple)
            }
            Spacer()
        }
        .padding(24)
    }

    private var accountTab: some View {
        VStack(spacing: 16) {
            Text(client.userDisplay.isEmpty ? "حساب برق" : client.userDisplay)
                .font(.title3.bold())
            Text("حقوق 56r & buhlal • صنع إماراتي")
                .font(.subheadline)
                .foregroundColor(.purple)
            Button("تسجيل الخروج") {
                client.token = ""
            }
            .buttonStyle(.bordered)
        }
        .padding()
    }

    private func downloadSheet(for item: BarqTransfer) -> some View {
        VStack(spacing: 18) {
            Text("وين تبي تحفظه؟ (Photo ولا Files)")
                .font(.title3.bold())
            Text(item.fileName)
                .font(.caption)
                .foregroundColor(.secondary)

            Picker("الجودة", selection: $selectedQuality) {
                ForEach(qualities, id: \.self) { q in
                    Text(q == "original" ? "الأصلية" : q).tag(q)
                }
            }
            .pickerStyle(.segmented)

            Button {
                Task {
                    await client.downloadToPhotos(item: item, quality: selectedQuality)
                    selectedItem = nil
                }
            } label: {
                Label("حفظ في الصور (Photo)", systemImage: "photo.fill")
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(violet)
                    .foregroundColor(.white)
                    .cornerRadius(14)
            }

            Button {
                Task {
                    _ = await client.downloadToFiles(item: item, quality: selectedQuality)
                    selectedItem = nil
                }
            } label: {
                Label("حفظ في الملفات (Files)", systemImage: "folder.fill")
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.secondary.opacity(0.2))
                    .cornerRadius(14)
            }
        }
        .padding(24)
        .presentationDetents([.medium])
    }
}
