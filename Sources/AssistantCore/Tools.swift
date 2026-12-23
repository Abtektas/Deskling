import FoundationModels

// Names and descriptions are part of every request, so they stay very short.

struct OpenAppTool: Tool {
    let executor: ToolExecutor
    let name = "openApp"
    let description = "Open a Mac app."

    @Generable struct Arguments {
        @Guide(description: "App name") var name: String
    }

    func call(arguments: Arguments) async throws -> String {
        try await executor.openApp(name: arguments.name, arguments: arguments.generatedContent.jsonString)
    }
}

struct FindFilesTool: Tool {
    let executor: ToolExecutor
    let name = "findFiles"
    let description = "Find files on this Mac by name."

    @Generable struct Arguments {
        @Guide(description: "Words in the file name") var name: String
    }

    func call(arguments: Arguments) async throws -> String {
        try await executor.findFiles(name: arguments.name, arguments: arguments.generatedContent.jsonString)
    }
}

struct OpenFileTool: Tool {
    let executor: ToolExecutor
    let name = "openFile"
    let description = "Open a file or show it in Finder."

    @Generable enum Action { case open, showInFinder }

    @Generable struct Arguments {
        @Guide(description: "File name or path") var file: String
        var action: Action
    }

    func call(arguments: Arguments) async throws -> String {
        try await executor.openFile(arguments.file, inFinder: arguments.action == .showInFinder,
                                    arguments: arguments.generatedContent.jsonString)
    }
}

struct SystemStatusTool: Tool {
    let executor: ToolExecutor
    let name = "systemStatus"
    let description = "Get this Mac's battery, disk, memory and macOS version."

    @Generable struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        try await executor.systemStatus(arguments: arguments.generatedContent.jsonString)
    }
}

struct CreateReminderTool: Tool {
    let executor: ToolExecutor
    let name = "createReminder"
    let description = "Create a reminder."

    @Generable struct Arguments {
        var title: String
        @Guide(description: "yyyy-MM-dd HH:mm, only if the user gave a time") var due: String?
    }

    func call(arguments: Arguments) async throws -> String {
        try await executor.createReminder(title: arguments.title, due: arguments.due,
                                          arguments: arguments.generatedContent.jsonString)
    }
}

extension ToolExecutor {
    public nonisolated var tools: [any Tool] {
        [OpenAppTool(executor: self), FindFilesTool(executor: self), OpenFileTool(executor: self),
         SystemStatusTool(executor: self), CreateReminderTool(executor: self)]
    }
}
