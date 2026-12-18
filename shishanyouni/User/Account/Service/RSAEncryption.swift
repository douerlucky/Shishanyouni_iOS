//
//  RSA.swift
//  shishanyouni
//
//  Created by douer_lucky on 2026/2/8.
//

import Foundation
import Security

private enum RSAEncryptError: Error {
    case invalidPEM
    case keyCreateFailed
    case encryptFailed
}

private func makePublicKey(from pem: String) throws -> SecKey {
    let base64Body = pem
        .replacingOccurrences(of: "-----BEGIN PUBLIC KEY-----", with: "")
        .replacingOccurrences(of: "-----END PUBLIC KEY-----", with: "")
        .components(separatedBy: .whitespacesAndNewlines)
        .filter { !$0.isEmpty }
        .joined()
    guard let keyData = Data(base64Encoded: base64Body) else {
        throw RSAEncryptError.invalidPEM
    }

    let attributes: [String: Any] = [
        kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
        kSecAttrKeyClass as String: kSecAttrKeyClassPublic
    ]
    var error: Unmanaged<CFError>?
    guard let key = SecKeyCreateWithData(keyData as CFData, attributes as CFDictionary, &error) else {
        throw error?.takeRetainedValue() ?? RSAEncryptError.keyCreateFailed
    }
    return key
}

private func rsaPKCS1EncryptToBase64(_ plainText: String, publicKeyPEM: String) throws -> String {
    let key = try makePublicKey(from: publicKeyPEM)
    let data = Data(plainText.utf8)
    guard SecKeyIsAlgorithmSupported(key, .encrypt, .rsaEncryptionPKCS1) else {
        throw RSAEncryptError.encryptFailed
    }
    var error: Unmanaged<CFError>?
    guard let encrypted = SecKeyCreateEncryptedData(
        key,
        .rsaEncryptionPKCS1,
        data as CFData,
        &error
    ) else {
        throw error?.takeRetainedValue() ?? RSAEncryptError.encryptFailed
    }
    return (encrypted as Data).base64EncodedString()
}

func encryptSchoolPassword(password: String) -> String? {
    do {
        // 华农 CAS 默认使用 PKCS1 填充
        let encrypted = try rsaPKCS1EncryptToBase64(password, publicKeyPEM: PublicKeys.school)
        return "__RSA__" + encrypted
    } catch {
        print("encrypt failed: \(error)")
        return nil
    }
}

func encryptShishanyouniPassword(password: String) -> String? {
    do {
        // 狮山有你也走 PKCS1
        let encrypted = try rsaPKCS1EncryptToBase64(password, publicKeyPEM: PublicKeys.shishanyouni)
        return encrypted + "_RSA"
    } catch {
        print("encrypt failed: \(error)")
        return nil
    }
}
