import Foundation

/// accounts.json in the app's data folder (`AppPaths`). Never contains tokens.
enum AccountStore {
    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    struct Contents {
        var accounts: [Account] = []
        /// False when the file has something that could not be read.
        var isComplete = true
    }

    /// One item of the list. An account that can't be read doesn't take the others with it.
    private struct Item: Decodable {
        let account: Account?

        init(from decoder: Decoder) {
            account = try? Account(from: decoder)
        }
    }

    static func load(from url: URL) -> Contents {
        guard FileManager.default.fileExists(atPath: url.path) else { return Contents() }
        do {
            let items = try decoder.decode([Item].self, from: Data(contentsOf: url))
            let accounts = items.compactMap(\.account)
            if accounts.count < items.count {
                Log.app.error("accounts.json: \(items.count - accounts.count) de \(items.count) contas ilegíveis")
            }
            return Contents(accounts: accounts, isComplete: accounts.count == items.count)
        } catch {
            Log.app.error("accounts.json inválido: \(error.localizedDescription, privacy: .public)")
            return Contents(isComplete: false)
        }
    }

    /// Before replacing a file with something unreadable, copies it to `accounts.json.invalid`. If
    /// the copy fails, the file stays as it is.
    static func save(_ accounts: [Account], to url: URL) {
        do {
            if !load(from: url).isComplete {
                try PrivateFile.replace(url.appendingPathExtension("invalid"), with: Data(contentsOf: url))
            }
            let data = try encoder.encode(accounts)
            try PrivateFile.replace(url, with: data)
        } catch {
            Log.app.error("Falha ao salvar accounts.json: \(error.localizedDescription, privacy: .public)")
        }
    }
}
