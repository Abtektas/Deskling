import Foundation
import FoundationModels

/// Everything that can stop a reply, reduced to what the user needs to be told.
public enum ChatFailure: Error, Equatable, Sendable {
    case contextOverflow, guardrail, refusal, unsupportedLanguage, rateLimited, modelUnavailable, cancelled
    case other(String)

    public init(_ error: any Error) {
        if let failure = error as? ChatFailure { self = failure; return }
        if error is CancellationError { self = .cancelled; return }
        if let toolError = error as? LanguageModelSession.ToolCallError {
            self.init(toolError.underlyingError)
            return
        }
        // macOS 27 throws new error types; macOS 26 throws GenerationError.
        if #available(macOS 27.0, *) {
            if let modelError = error as? LanguageModelError {
                switch modelError {
                case .contextSizeExceeded: self = .contextOverflow
                case .guardrailViolation: self = .guardrail
                case .refusal: self = .refusal
                case .unsupportedLanguageOrLocale: self = .unsupportedLanguage
                case .rateLimited: self = .rateLimited
                default: self = .other(error.localizedDescription)
                }
                return
            }
            if let modelError = error as? SystemLanguageModel.Error, case .assetsUnavailable = modelError {
                self = .modelUnavailable
                return
            }
        }
        if let generationError = error as? LanguageModelSession.GenerationError {
            switch generationError {
            case .exceededContextWindowSize: self = .contextOverflow
            case .guardrailViolation: self = .guardrail
            case .refusal: self = .refusal
            case .unsupportedLanguageOrLocale: self = .unsupportedLanguage
            case .rateLimited: self = .rateLimited
            case .assetsUnavailable: self = .modelUnavailable
            default: self = .other(error.localizedDescription)
            }
            return
        }
        self = .other(error.localizedDescription)
    }

    public var message: String {
        switch self {
        case .contextOverflow: String(localized: "This message is too long for the on-device model. Try a shorter one.")
        case .guardrail: String(localized: "Apple's safety filter blocked this request or its reply. Try rephrasing it.")
        case .refusal: String(localized: "The model declined to answer this request.")
        case .unsupportedLanguage: String(localized: "The on-device model doesn't support this language.")
        case .rateLimited: String(localized: "The model is busy. Try again in a moment.")
        case .modelUnavailable: String(localized: "The on-device model isn't available right now.")
        case .cancelled: String(localized: "Stopped.")
        case .other(let detail): String(localized: "Something went wrong: \(detail)")
        }
    }
}

extension SystemLanguageModel.Availability {
    /// Why the model can't be used, or nil when it can.
    public var problem: String? {
        switch self {
        case .available: nil
        case .unavailable(.deviceNotEligible):
            String(localized: "This Mac doesn't support Apple Intelligence. A Mac with Apple silicon is required.")
        case .unavailable(.appleIntelligenceNotEnabled):
            String(localized: "Apple Intelligence is turned off. Turn it on in System Settings to use this app.")
        case .unavailable(.modelNotReady):
            String(localized: "The on-device model isn't ready. macOS may still be downloading it. Try again later.")
        case .unavailable:
            String(localized: "The on-device model is unavailable for an unknown reason.")
        }
    }
}
