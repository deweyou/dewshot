// Export only the identity which signed the installed DewShot website build.
// A keychain-wide "security export -t identities" would include unrelated keys.
#import <Foundation/Foundation.h>
#import <Security/Security.h>

static void require(BOOL condition, NSString *message) {
    if (!condition) {
        fprintf(stderr, "%s\n", message.UTF8String);
        exit(1);
    }
}

static void check(OSStatus status) {
    if (status != errSecSuccess) {
        NSString *detail = CFBridgingRelease(SecCopyErrorMessageString(status, NULL));
        require(NO, [NSString stringWithFormat:@"Security.framework (%d): %@", (int)status, detail]);
    }
}

// Keep the keychain-backed certificate reference. A certificate created from
// DER alone can locate a key but cannot always be exported as a PKCS#12 pair.
static OSStatus findIdentity(SecCertificateRef expected, SecIdentityRef *result) {
    NSData *serial = CFBridgingRelease(SecCertificateCopySerialNumberData(expected, NULL));
    require(serial != nil, @"Invalid certificate serial number.");
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassIdentity,
        (__bridge id)kSecAttrSerialNumber: serial,
        (__bridge id)kSecReturnRef: @YES,
        (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitAll
    };
    CFTypeRef raw = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &raw);
    if (status != errSecSuccess) return status;
    NSArray *matches = CFBridgingRelease(raw);
    for (id match in matches) {
        SecIdentityRef candidate = (__bridge SecIdentityRef)match;
        SecCertificateRef leaf = NULL;
        check(SecIdentityCopyCertificate(candidate, &leaf));
        BOOL same = CFEqual(leaf, expected);
        CFRelease(leaf);
        if (same) {
            *result = (SecIdentityRef)CFRetain(candidate);
            return errSecSuccess;
        }
    }
    return errSecItemNotFound;
}

static NSData *exportIdentity(SecIdentityRef identity, NSString *password) {
    SecItemImportExportKeyParameters params = {0};
    params.version = SEC_KEY_IMPORT_EXPORT_PARAMS_VERSION;
    params.passphrase = (__bridge CFStringRef)password;
    CFDataRef data = NULL;
    check(SecItemExport(identity, kSecFormatPKCS12, 0, &params, &data));
    return CFBridgingRelease(data);
}

static void validate(NSData *data, NSString *password, SecCertificateRef expected) {
    NSDictionary *options = @{
        (__bridge id)kSecImportExportPassphrase: password,
        (__bridge id)kSecImportToMemoryOnly: @YES
    };
    CFArrayRef raw = NULL;
    check(SecPKCS12Import((__bridge CFDataRef)data, (__bridge CFDictionaryRef)options, &raw));
    NSArray *items = CFBridgingRelease(raw);
    require(items.count == 1, @"Expected one Developer ID identity.");
    SecIdentityRef identity = (__bridge SecIdentityRef)items[0][(__bridge id)kSecImportItemIdentity];
    require(identity != NULL, @"Missing Developer ID private key.");
    SecCertificateRef leaf = NULL;
    check(SecIdentityCopyCertificate(identity, &leaf));
    require(CFEqual(leaf, expected), @"Certificate does not match the installed DewShot release.");
    CFRelease(leaf);
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        require(argc == 4, @"Use backup-signing.sh or restore-signing.sh.");
        NSString *mode = @(argv[1]);
        NSData *cert = [NSData dataWithContentsOfFile:@(argv[2])];
        require(cert.length > 0, @"Missing reference certificate.");
        SecCertificateRef expected = SecCertificateCreateWithData(NULL, (__bridge CFDataRef)cert);
        require(expected != NULL, @"Invalid reference certificate.");
        SecIdentityRef identity = NULL;
        OSStatus found = findIdentity(expected, &identity);
        if ([mode isEqual:@"check"]) {
            check(found);
            return 0;
        }
        NSString *password = [[NSString alloc] initWithData:NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile
                                                 encoding:NSUTF8StringEncoding];
        require(password.length > 0, @"A nonempty PKCS#12 password is required.");
        NSString *path = @(argv[3]);
        if ([mode isEqual:@"backup"]) {
            check(found);
            NSData *data = exportIdentity(identity, password);
            validate(data, password, expected);
            require([data writeToFile:path options:NSDataWritingWithoutOverwriting error:nil],
                    @"Cannot save the encrypted PKCS#12 file.");
        } else {
            require([mode isEqual:@"restore"] || [mode isEqual:@"verify"], @"Invalid mode.");
            NSData *data = [NSData dataWithContentsOfFile:path];
            require(data.length > 0, @"Missing PKCS#12 file.");
            validate(data, password, expected);
            if ([mode isEqual:@"restore"] && found != errSecSuccess) {
                if (found != errSecItemNotFound) check(found);
                NSDictionary *options = @{(__bridge id)kSecImportExportPassphrase: password};
                CFArrayRef imported = NULL;
                check(SecPKCS12Import((__bridge CFDataRef)data, (__bridge CFDictionaryRef)options, &imported));
                CFRelease(imported);
                check(findIdentity(expected, &identity));
            }
        }
        if (identity) CFRelease(identity);
        CFRelease(expected);
    }
    return 0;
}
