import Foundation
import Photos

struct BarqTransfer: Identifiable, Codable {
    let id: String
    let fileName: String
    let sizeBytes: Int64
    let mediaKind: String
    let direction: String
    let defaultQuality: String
    let height: Int?
}

struct BarqAuthResponse: Codable {
    let token: String
    let user: BarqUser
}

struct BarqUser: Codable {
    let id: String
    let username: String
    let displayName: String
}

@MainActor
final class BarqClient: ObservableObject {
    @Published var serverUrl: String {
        didSet { UserDefaults.standard.set(serverUrl, forKey: "barq_server") }
    }
    @Published var token: String {
        didSet { UserDefaults.standard.set(token, forKey: "barq_token") }
    }
    @Published var userDisplay: String = ""
    @Published var transfers: [BarqTransfer] = []
    @Published var statusMessage: String = ""
    @Published var isBusy: Bool = false

    init() {
        self.serverUrl = UserDefaults.standard.string(forKey: "barq_server") ?? "http://buhlal.local:7331"
        self.token = UserDefaults.standard.string(forKey: "barq_token") ?? ""
    }

    func auth(username: String, password: String, displayName: String, isRegister: Bool) async {
        isBusy = true
        statusMessage = ""
        defer { isBusy = false }

        let endpoint = isRegister ? "/api/auth/register" : "/api/auth/login"
        guard let url = URL(string: "\(serverUrl)\(endpoint)") else {
            statusMessage = "رابط الخادم غير صالح"
            return
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: String] = [
            "username": username,
            "password": password,
            "displayName": displayName,
            "deviceName": "iPhone",
            "platform": "iphone"
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                statusMessage = "تحقق من اسم المستخدم أو كلمة المرور أو اتصال الشبكة"
                return
            }
            let decoded = try JSONDecoder().decode(BarqAuthResponse.self, from: data)
            self.token = decoded.token
            self.userDisplay = "\(decoded.user.displayName) (@\(decoded.user.username))"
            await fetchTransfers()
        } catch {
            statusMessage = "تعذر الاتصال بالبيسي: \(error.localizedDescription)"
        }
    }

    func fetchTransfers() async {
        guard !token.isEmpty, let url = URL(string: "\(serverUrl)/api/transfers") else { return }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            self.transfers = try JSONDecoder().decode([BarqTransfer].self, from: data)
        } catch {
            statusMessage = "فشل تحديث القائمة"
        }
    }

    func downloadToPhotos(item: BarqTransfer, quality: String) async {
        isBusy = true
        statusMessage = "جاري تجهيز الجودة وحفظها في الصور..."
        defer { isBusy = false }

        let urlStr = "\(serverUrl)/api/transfers/\(item.id)/download?quality=\(quality)&mode=media&token=\(token)"
        guard let url = URL(string: urlStr) else { return }

        do {
            let (tempUrl, _) = try await URLSession.shared.download(from: url)
            let ext = item.mediaKind == "video" ? "mp4" : "jpg"
            let destUrl = FileManager.default.temporaryDirectory.appendingPathComponent("\(item.id).\(ext)")
            try? FileManager.default.removeItem(at: destUrl)
            try FileManager.default.moveItem(at: tempUrl, to: destUrl)

            try await PHPhotoLibrary.shared().performChanges {
                if item.mediaKind == "video" {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: destUrl)
                } else {
                    PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: destUrl)
                }
            }
            statusMessage = "تم الحفظ في ألبوم الصور بنجاح"
        } catch {
            statusMessage = "تعذر الحفظ في الصور: \(error.localizedDescription)"
        }
    }

    func downloadToFiles(item: BarqTransfer, quality: String) async -> URL? {
        isBusy = true
        statusMessage = "جاري تنزيل الملف..."
        defer { isBusy = false }

        let urlStr = "\(serverUrl)/api/transfers/\(item.id)/download?quality=\(quality)&mode=file&token=\(token)"
        guard let url = URL(string: urlStr) else { return nil }

        do {
            let (tempUrl, _) = try await URLSession.shared.download(from: url)
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let dest = docs.appendingPathComponent(item.fileName)
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: tempUrl, to: dest)
            statusMessage = "تم الحفظ في تطبيق الملفات (Files)"
            return dest
        } catch {
            statusMessage = "فشل التنزيل: \(error.localizedDescription)"
            return nil
        }
    }

    func uploadData(data: Data, fileName: String, mimeType: String, quality: String) async {
        guard !token.isEmpty, let url = URL(string: "\(serverUrl)/api/transfers/upload") else { return }
        isBusy = true
        statusMessage = "جاري الإرسال إلى البيسي..."
        defer { isBusy = false }

        let boundary = "BarqBoundary-\(UUID().uuidString)"
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        func appendField(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }
        appendField("direction", "mobile-to-pc")
        appendField("quality", quality)
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"files\"; filename=\"\(fileName)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body

        do {
            let (_, _) = try await URLSession.shared.data(for: req)
            statusMessage = "تم الإرسال إلى البيسي بنجاح"
            await fetchTransfers()
        } catch {
            statusMessage = "فشل الإرسال: \(error.localizedDescription)"
        }
    }
}
