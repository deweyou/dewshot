#!/usr/bin/env swift
import AppKit
import Darwin
import Foundation

struct Session: Codable {
    var id = UUID()
    let dev: URL
    let production: URL
    let restoreOnQuit: Bool
}

struct SessionError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

let devID = "dev.deweyou.dewshot.dev"
let productionID = "dev.deweyou.dewshot"
let files = FileManager.default
let folder = URL.applicationSupportDirectory.appending(path: "DewShot Development")
let state = folder.appending(path: "session.json")
let installedProduction = appPath(named: "DewShot.app", in: URL(fileURLWithPath: "/Applications"))

func appPath(named name: String, in directory: URL) -> URL {
    let entries = (try? files.contentsOfDirectory(atPath: directory.path)) ?? []
    let installedName = entries.first { $0 == name }
        ?? entries.first { $0.caseInsensitiveCompare(name) == .orderedSame }
    return directory.appending(path: installedName ?? name)
}

func locked<T>(_ work: () throws -> T) throws -> T {
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    let fd = open(folder.appending(path: "lock").path, O_CREAT | O_RDWR, 0o600)
    guard fd >= 0 else { throw SessionError("Cannot open the session lock.") }
    defer { close(fd) }
    guard flock(fd, LOCK_EX) == 0 else { throw SessionError("Cannot lock the development session.") }
    return try work()
}

func savedSession() throws -> Session? {
    guard files.fileExists(atPath: state.path) else { return nil }
    return try JSONDecoder().decode(Session.self, from: Data(contentsOf: state))
}

func instances(_ id: String) -> [NSRunningApplication] {
    NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { !$0.isTerminated }
}

func quit(_ apps: [NSRunningApplication]) throws {
    for app in apps where !app.isTerminated {
        guard app.terminate() || app.isTerminated else {
            throw SessionError("Quit \(app.localizedName ?? "DewShot") normally and retry.")
        }
    }
    let deadline = Date().addingTimeInterval(10)
    while apps.contains(where: { !$0.isTerminated }) {
        guard Date() < deadline else { throw SessionError("The app is still running. Finish any recording, quit it and retry.") }
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    }
}

func verify(_ url: URL, id: String) throws {
    guard Bundle(url: url)?.bundleIdentifier == id else {
        throw SessionError("Expected \(id) at \(url.path).")
    }
}

func launch(_ url: URL, id: String, arguments: [String] = []) throws -> NSRunningApplication {
    try verify(url, id: id)
    let path = url.resolvingSymlinksInPath().standardizedFileURL.path
    if let existing = instances(id).first(where: { $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL.path == path }) {
        return existing
    }
    var result: Result<NSRunningApplication, Error>?
    let config = NSWorkspace.OpenConfiguration()
    config.arguments = arguments
    NSWorkspace.shared.openApplication(at: url, configuration: config) { app, error in
        if let app { result = .success(app) }
        else { result = .failure(error ?? SessionError("Could not launch \(path).")) }
    }
    while result == nil { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
    let app = try result!.get()
    guard app.bundleURL?.resolvingSymlinksInPath().standardizedFileURL.path == path else {
        throw SessionError("macOS opened another copy of \(id). Quit that copy and retry.")
    }
    return app
}

func start(_ override: String?, settings: Bool, hotkeys: Bool) throws -> (Session, NSRunningApplication) {
    let prior = try savedSession()
    let runningDev = instances(devID)
    let runningProduction = instances(productionID)
    guard runningProduction.count <= 1, runningDev.count <= 1 else {
        throw SessionError("Multiple copies are running. Quit the extra copies before starting a session.")
    }
    let installedDev = appPath(named: "DewShot Dev.app", in: files.homeDirectoryForCurrentUser.appending(path: "Applications"))
    let sandboxDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: ".build/app-sandbox")
    let sandboxDev = appPath(named: "DewShot Dev.app", in: sandboxDirectory)
    let dev = override.map { URL(fileURLWithPath: $0).standardizedFileURL }
        ?? prior?.dev ?? runningDev.first?.bundleURL ?? (files.fileExists(atPath: installedDev.path) ? installedDev : sandboxDev)
    let production = runningProduction.first?.bundleURL ?? prior?.production ?? installedProduction
    try verify(dev, id: devID)
    if let running = runningDev.first?.bundleURL, running.standardizedFileURL.path != dev.standardizedFileURL.path {
        throw SessionError("A different Dev build is running at \(running.path). Quit it and retry.")
    }
    let restoreProduction = prior?.restoreOnQuit == true || (hotkeys && !runningProduction.isEmpty)
    if restoreProduction {
        try verify(production, id: productionID)
    }
    // Launch arguments only take effect in a new process.
    try quit(runningDev)
    let session = Session(dev: dev, production: production, restoreOnQuit: hotkeys && restoreProduction)
    try JSONEncoder().encode(session).write(to: state, options: .atomic)
    do {
        if hotkeys {
            try quit(runningProduction)
        } else if restoreProduction {
            _ = try launch(production, id: productionID)
        }
        var arguments: [String] = []
        if hotkeys { arguments.append("--hotkeys") }
        if settings { arguments.append("--settings") }
        return (session, try launch(dev, id: devID, arguments: arguments))
    } catch {
        if instances(devID).isEmpty {
            if restoreProduction { _ = try launch(production, id: productionID) }
            try files.removeItem(at: state)
        }
        throw error
    }
}

do {
    let args = Array(CommandLine.arguments.dropFirst())
    switch args.first {
    case "start":
        let paths = args.dropFirst().filter { $0 != "--settings" && $0 != "--hotkeys" }
        guard paths.count <= 1, paths.first?.hasPrefix("--") != true else {
            throw SessionError("Expected --settings, --hotkeys, or one Dev app path.")
        }
        let hotkeys = args.contains("--hotkeys")
        let (session, app) = try locked { try start(paths.first, settings: args.contains("--settings"), hotkeys: hotkeys) }
        let mode = hotkeys ? "global shortcuts" : "parallel"
        print("Dev is running at \(session.dev.path) in \(mode) mode. Use dev-session.swift stop to end the session.")
        while !app.isTerminated { RunLoop.current.run(until: Date().addingTimeInterval(0.5)) }
        try locked {
            guard try savedSession()?.id == session.id, instances(devID).isEmpty else { return }
            if session.restoreOnQuit { _ = try launch(session.production, id: productionID) }
            try files.removeItem(at: state)
        }
    case "stop" where args.count == 1:
        try locked {
            let session = try savedSession()
            try quit(instances(devID))
            if let session, session.restoreOnQuit {
                _ = try launch(session.production, id: productionID)
                print("Production is running at \(session.production.path).")
            }
            if session != nil { try files.removeItem(at: state) }
            print("Dev has stopped.")
        }
    default:
        throw SessionError("Usage: scripts/dev-session.swift start [--settings] [--hotkeys] [path-to-dev.app] | stop")
    }
} catch {
    fputs("\(error.localizedDescription)\n", stderr)
    exit(1)
}
