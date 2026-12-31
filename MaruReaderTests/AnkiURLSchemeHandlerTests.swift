// AnkiURLSchemeHandlerTests.swift
// MaruReader
// Copyright (c) 2026  Samuel Smoker
//
// MaruReader is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// MaruReader is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with MaruReader.  If not, see <http://www.gnu.org/licenses/>.

import Foundation
@testable import MaruAnki
@testable import MaruDictionaryUICommon
@testable import MaruReaderCore
import Testing
import WebKit

struct AnkiURLSchemeHandlerTests {
    @Test func stateReturnsDisabledWhenManagerNotReady() async throws {
        let response = makeResponse(termKey: "neko|ねこ")
        let manager = MockAnkiConnectionManager(isReady: false, profileName: "Default", addResult: .success(makeNoteResult()))
        let noteService = MockAnkiNoteService(existingTermKeys: [])
        let handler = AnkiURLSchemeHandler(noteService: noteService, managerFactory: { manager })
        let provider = MockLookupProvider(response: response)
        await handler.setLookupProvider(provider)

        let request = makeStateRequest(requestId: response.requestID.uuidString, terms: [
            AnkiStateRequestTerm(termKey: "neko|ねこ", expression: "neko", reading: "ねこ"),
        ])
        let data = try await collectResponseBody(from: handler, request: request)
        let decoded = try JSONDecoder().decode(AnkiStateResponse.self, from: data)

        #expect(decoded.enabled == false)
        #expect(decoded.states.isEmpty)
    }

    @Test func stateReturnsTermStatesWhenReady() async throws {
        let response = makeResponse(termKey: "neko|ねこ")
        let manager = MockAnkiConnectionManager(isReady: true, profileName: "Default", addResult: .success(makeNoteResult()))
        let noteService = MockAnkiNoteService(existingTermKeys: ["neko|ねこ"])
        let handler = AnkiURLSchemeHandler(noteService: noteService, managerFactory: { manager })
        let provider = MockLookupProvider(response: response)
        await handler.setLookupProvider(provider)

        let request = makeStateRequest(requestId: response.requestID.uuidString, terms: [
            AnkiStateRequestTerm(termKey: "neko|ねこ", expression: "neko", reading: "ねこ"),
            AnkiStateRequestTerm(termKey: "inu|いぬ", expression: "inu", reading: "いぬ"),
        ])
        let data = try await collectResponseBody(from: handler, request: request)
        let decoded = try JSONDecoder().decode(AnkiStateResponse.self, from: data)

        #expect(decoded.enabled == true)
        #expect(decoded.states["neko|ねこ"] == "exists")
        #expect(decoded.states["inu|いぬ"] == "ready")
    }

    @Test func stateMarksTermsAnkiAlreadyHasAsExisting() async throws {
        let response = makeResponse(termKey: "neko|ねこ")
        let manager = MockAnkiConnectionManager(
            isReady: true,
            profileName: "Default",
            addResult: .success(makeNoteResult()),
            ankiExpressions: ["inu", "neko"]
        )
        let noteService = MockAnkiNoteService(existingTermKeys: ["neko|ねこ"])
        let handler = AnkiURLSchemeHandler(noteService: noteService, managerFactory: { manager })
        let provider = MockLookupProvider(response: response)
        await handler.setLookupProvider(provider)

        let request = makeStateRequest(requestId: response.requestID.uuidString, terms: [
            AnkiStateRequestTerm(termKey: "neko|ねこ", expression: "neko", reading: "ねこ"),
            AnkiStateRequestTerm(termKey: "inu|いぬ", expression: "inu", reading: "いぬ"),
            AnkiStateRequestTerm(termKey: "tori|とり", expression: "tori", reading: "とり"),
        ])
        let data = try await collectResponseBody(from: handler, request: request)
        let decoded = try JSONDecoder().decode(AnkiStateResponse.self, from: data)

        #expect(decoded.states["neko|ねこ"] == "exists")
        #expect(decoded.states["inu|いぬ"] == "exists")
        #expect(decoded.states["tori|とり"] == "ready")
        #expect(await manager.ankiQueriedExpressions == ["inu", "tori"])
    }

    @Test func addNoteReturnsSuccessAndRecordsNote() async throws {
        let response = makeResponse(termKey: "neko|ねこ")
        let manager = MockAnkiConnectionManager(isReady: true, profileName: "Default", addResult: .success(makeNoteResult()))
        let noteService = MockAnkiNoteService(existingTermKeys: [])
        let handler = AnkiURLSchemeHandler(noteService: noteService, managerFactory: { manager })
        let provider = MockLookupProvider(response: response)
        await handler.setLookupProvider(provider)

        let request = makeAddRequest(
            requestId: response.requestID.uuidString,
            termKey: "neko|ねこ",
            expression: "neko",
            reading: "ねこ",
            audioURL: ""
        )
        let data = try await collectResponseBody(from: handler, request: request)
        let decoded = try JSONDecoder().decode(AnkiAddResponse.self, from: data)

        #expect(decoded.state == "success")
        let recorded = await noteService.recordedNotes
        #expect(recorded.count == 1)
        #expect(recorded.first?.expression == "neko")
    }

    @Test func addNotePassesSelectionTextToResolver() async throws {
        let response = makeResponse(termKey: "neko|ねこ")
        let manager = MockAnkiConnectionManager(isReady: true, profileName: "Default", addResult: .success(makeNoteResult()))
        let noteService = MockAnkiNoteService(existingTermKeys: [])
        let handler = AnkiURLSchemeHandler(noteService: noteService, managerFactory: { manager })
        let provider = MockLookupProvider(response: response)
        await handler.setLookupProvider(provider)

        let request = makeAddRequest(
            requestId: response.requestID.uuidString,
            termKey: "neko|ねこ",
            expression: "neko",
            reading: "ねこ",
            audioURL: "",
            selectionText: "selected plain text"
        )
        let data = try await collectResponseBody(from: handler, request: request)
        let decoded = try JSONDecoder().decode(AnkiAddResponse.self, from: data)

        #expect(decoded.state == "success")
        let submitted = await manager.submittedFields
        #expect(submitted?["Back"]?.first?.text == "selected plain text")
        #expect(await manager.submittedAllowDuplicate == false)
    }

    @Test func addNoteOpensEditorForKnownDuplicateAndSubmitsItAllowed() async throws {
        let response = makeResponse(termKey: "neko|ねこ")
        let manager = MockAnkiConnectionManager(isReady: true, profileName: "Default", addResult: .success(makeNoteResult()), isDuplicate: true)
        let noteService = MockAnkiNoteService(existingTermKeys: [])
        let handler = AnkiURLSchemeHandler(noteService: noteService, managerFactory: { manager })
        await handler.setLookupProvider(MockLookupProvider(response: response))
        let recorder = EditRequestRecorder()
        await handler.setEditHandler { context in
            Task { await recorder.record(context) }
        }

        let request = makeAddRequest(requestId: response.requestID.uuidString, termKey: "neko|ねこ", expression: "neko", reading: "ねこ", audioURL: "")
        let data = try await collectResponseBody(from: handler, request: request)
        let decoded = try JSONDecoder().decode(AnkiAddResponse.self, from: data)

        #expect(decoded.state == "exists")
        #expect(await manager.submittedFields == nil)
        #expect(await noteService.recordedNotes.isEmpty)

        let context = try #require(await recorder.firstContext())
        #expect(context.isDuplicate)

        let state = await context.submit(context.draft)
        #expect(state == "success")
        #expect(await manager.submittedAllowDuplicate == true)
        #expect(await noteService.recordedNotes.count == 1)
    }

    @Test func addNoteAddsDirectlyForKnownDuplicateWithoutEditorHost() async throws {
        let response = makeResponse(termKey: "neko|ねこ")
        let manager = MockAnkiConnectionManager(isReady: true, profileName: "Default", addResult: .failure(AnkiConnectionManagerError.duplicateNote), isDuplicate: true)
        let handler = AnkiURLSchemeHandler(noteService: MockAnkiNoteService(existingTermKeys: []), managerFactory: { manager })
        await handler.setLookupProvider(MockLookupProvider(response: response))

        let request = makeAddRequest(requestId: response.requestID.uuidString, termKey: "neko|ねこ", expression: "neko", reading: "ねこ", audioURL: "")
        let data = try await collectResponseBody(from: handler, request: request)
        let decoded = try JSONDecoder().decode(AnkiAddResponse.self, from: data)

        #expect(decoded.state == "exists")
        #expect(await manager.submittedAllowDuplicate == false)
    }

    @Test func addNoteReturnsExistsOnDuplicateError() async throws {
        let response = makeResponse(termKey: "neko|ねこ")
        let manager = MockAnkiConnectionManager(isReady: true, profileName: "Default", addResult: .failure(AnkiConnectionManagerError.duplicateNote))
        let noteService = MockAnkiNoteService(existingTermKeys: [])
        let handler = AnkiURLSchemeHandler(noteService: noteService, managerFactory: { manager })
        let provider = MockLookupProvider(response: response)
        await handler.setLookupProvider(provider)

        let request = makeAddRequest(
            requestId: response.requestID.uuidString,
            termKey: "neko|ねこ",
            expression: "neko",
            reading: "ねこ",
            audioURL: ""
        )
        let data = try await collectResponseBody(from: handler, request: request)
        let decoded = try JSONDecoder().decode(AnkiAddResponse.self, from: data)

        #expect(decoded.state == "exists")
        let recorded = await noteService.recordedNotes
        #expect(recorded.isEmpty)
    }

    @Test func addNoteReturnsErrorWhenTermMissing() async throws {
        let response = makeResponse(termKey: "neko|ねこ")
        let manager = MockAnkiConnectionManager(isReady: true, profileName: "Default", addResult: .success(makeNoteResult()))
        let noteService = MockAnkiNoteService(existingTermKeys: [])
        let handler = AnkiURLSchemeHandler(noteService: noteService, managerFactory: { manager })
        let provider = MockLookupProvider(response: response)
        await handler.setLookupProvider(provider)

        let request = makeAddRequest(
            requestId: response.requestID.uuidString,
            termKey: "inu|いぬ",
            expression: "inu",
            reading: "いぬ",
            audioURL: ""
        )
        let data = try await collectResponseBody(from: handler, request: request)
        let decoded = try JSONDecoder().decode(AnkiAddResponse.self, from: data)

        #expect(decoded.state == "error")
    }

    @Test func stateReportsConfiguredTapAction() async throws {
        let response = makeResponse(termKey: "neko|ねこ")
        let manager = MockAnkiConnectionManager(isReady: true, profileName: "Default", addResult: .success(makeNoteResult()))
        let handler = AnkiURLSchemeHandler(noteService: MockAnkiNoteService(existingTermKeys: []), managerFactory: { manager })
        await handler.setLookupProvider(MockLookupProvider(response: response))

        let previous = AnkiAddButtonPreferences.tapAction
        defer { AnkiAddButtonPreferences.tapAction = previous }
        AnkiAddButtonPreferences.tapAction = .openEditor

        let request = makeStateRequest(requestId: response.requestID.uuidString, terms: [
            AnkiStateRequestTerm(termKey: "neko|ねこ", expression: "neko", reading: "ねこ"),
        ])
        let data = try await collectResponseBody(from: handler, request: request)
        let decoded = try JSONDecoder().decode(AnkiStateResponse.self, from: data)

        #expect(decoded.tapAction == "edit")
    }

    @Test func editRequestHandsDraftToHostAndSubmitsEditedFields() async throws {
        let response = makeResponse(termKey: "neko|ねこ")
        let manager = MockAnkiConnectionManager(isReady: true, profileName: "Default", addResult: .success(makeNoteResult()))
        let noteService = MockAnkiNoteService(existingTermKeys: [])
        let handler = AnkiURLSchemeHandler(noteService: noteService, managerFactory: { manager })
        await handler.setLookupProvider(MockLookupProvider(response: response))
        let recorder = EditRequestRecorder()
        await handler.setEditHandler { context in
            Task { await recorder.record(context) }
        }

        let request = makeAddRequest(
            requestId: response.requestID.uuidString,
            termKey: "neko|ねこ",
            expression: "neko",
            reading: "ねこ",
            audioURL: "",
            selectionText: "selected",
            endpoint: "edit"
        )
        let data = try await collectResponseBody(from: handler, request: request)
        let decoded = try JSONDecoder().decode(AnkiAddResponse.self, from: data)
        #expect(decoded.state == "ready")

        let context = try #require(await recorder.firstContext())
        #expect(context.termGroup.termKey == "neko|ねこ")
        #expect(!context.isDuplicate)
        #expect(context.draft.fields.map(\.name) == ["Back", "Front"])
        #expect(context.draft.field(named: "Back")?.values.first?.resolved.text == "selected")
        let recordedBeforeSubmit = await noteService.recordedNotes
        #expect(recordedBeforeSubmit.isEmpty)

        var draft = context.draft
        try draft.update(field: "Front", value: #require(draft.field(named: "Front")?.values[0].id)) { $0.resolved = .text("edited") }
        let state = await context.submit(draft)

        #expect(state == "success")
        let submitted = await manager.submittedFields
        #expect(submitted?["Front"]?.first?.text == "edited")
        #expect(await manager.submittedAllowDuplicate == false)
        let recorded = await noteService.recordedNotes
        #expect(recorded.count == 1)
    }

    @Test func editRequestReturnsErrorWithoutHost() async throws {
        let response = makeResponse(termKey: "neko|ねこ")
        let manager = MockAnkiConnectionManager(isReady: true, profileName: "Default", addResult: .success(makeNoteResult()))
        let handler = AnkiURLSchemeHandler(noteService: MockAnkiNoteService(existingTermKeys: []), managerFactory: { manager })
        await handler.setLookupProvider(MockLookupProvider(response: response))

        let request = makeAddRequest(
            requestId: response.requestID.uuidString,
            termKey: "neko|ねこ",
            expression: "neko",
            reading: "ねこ",
            audioURL: "",
            endpoint: "edit"
        )
        let data = try await collectResponseBody(from: handler, request: request)
        let decoded = try JSONDecoder().decode(AnkiAddResponse.self, from: data)

        #expect(decoded.state == "error")
    }
}

private struct AnkiStateRequestTerm: Encodable {
    let termKey: String
    let expression: String
    let reading: String
}

private struct AnkiStateRequest: Encodable {
    let requestId: String
    let terms: [AnkiStateRequestTerm]
}

private struct AnkiStateResponse: Decodable {
    let enabled: Bool
    let states: [String: String]
    let tapAction: String?
}

private struct AnkiAddRequest: Encodable {
    let requestId: String
    let termKey: String
    let expression: String
    let reading: String
    let audioURL: String
    let selectionText: String?
}

private struct AnkiAddResponse: Decodable {
    let state: String
}

private actor MockLookupProvider: TextLookupSnapshotProviding {
    private let response: TextLookupResponse

    init(response: TextLookupResponse) {
        self.response = response
    }

    func requestId() async -> String? {
        response.requestID.uuidString
    }

    func snapshot() async throws -> TextLookupResponse? {
        response
    }

    func termGroup(for termKey: String) async throws -> GroupedSearchResults? {
        response.results.first { $0.termKey == termKey }
    }
}

private actor MockAnkiConnectionManager: AnkiConnectionManaging {
    private let ready: Bool
    private let profile: String?
    private let addResult: Result<NoteCreationResult, Error>
    private let duplicate: Bool
    private let ankiExpressions: Set<String>
    private(set) var submittedFields: [String: [TemplateResolvedValue]]?
    private(set) var submittedAllowDuplicate: Bool?
    private(set) var ankiQueriedExpressions: [String] = []

    init(
        isReady: Bool,
        profileName: String?,
        addResult: Result<NoteCreationResult, Error>,
        isDuplicate: Bool = false,
        ankiExpressions: Set<String> = []
    ) {
        ready = isReady
        profile = profileName
        self.addResult = addResult
        duplicate = isDuplicate
        self.ankiExpressions = ankiExpressions
    }

    var isReady: Bool {
        ready
    }

    var profileName: String? {
        profile
    }

    func makeNoteDraft(resolver: any TemplateValueResolver) async throws -> AnkiNoteDraft {
        guard ready else { throw AnkiConnectionManagerError.notReady }
        return await AnkiNoteDraft.resolve(fieldMap: AnkiFieldMap(map: ["Front": [.expression], "Back": [.selectionText]]), resolver: resolver)
    }

    func isDuplicate(expression _: String, reading _: String?, fields _: [String: [TemplateResolvedValue]]) async -> Bool {
        duplicate
    }

    func ankiDuplicates(for terms: [(expression: String, reading: String?)]) async -> [Bool] {
        ankiQueriedExpressions += terms.map(\.expression)
        return terms.map { ankiExpressions.contains($0.expression) }
    }

    func addNote(fields: [String: [TemplateResolvedValue]], allowDuplicate: Bool) async throws -> NoteCreationResult {
        submittedFields = fields
        submittedAllowDuplicate = allowDuplicate
        return try addResult.get()
    }
}

private actor MockAnkiNoteService: AnkiNoteServicing {
    let existingTermKeys: Set<String>
    private(set) var recordedNotes: [RecordedNote] = []

    init(existingTermKeys: Set<String>) {
        self.existingTermKeys = existingTermKeys
    }

    func getExistingNoteTermKeys(
        for _: [(expression: String, reading: String?)],
        profileName _: String
    ) async -> Set<String> {
        existingTermKeys
    }

    func recordNote(
        expression: String,
        reading: String?,
        profileName: String,
        deckName: String,
        modelName: String,
        fields: [String: String],
        tags: [String],
        ankiID: Int64?,
        pendingSync: Bool
    ) async throws -> UUID {
        let note = RecordedNote(
            expression: expression,
            reading: reading,
            profileName: profileName,
            deckName: deckName,
            modelName: modelName,
            fields: fields,
            tags: tags,
            ankiID: ankiID,
            pendingSync: pendingSync
        )
        recordedNotes.append(note)
        return UUID()
    }
}

private struct RecordedNote {
    let expression: String
    let reading: String?
    let profileName: String
    let deckName: String
    let modelName: String
    let fields: [String: String]
    let tags: [String]
    let ankiID: Int64?
    let pendingSync: Bool
}

private func makeNoteResult() -> NoteCreationResult {
    NoteCreationResult(
        ankiNoteID: 123,
        pendingSync: false,
        profileName: "Default",
        deckName: "Deck",
        modelName: "Model",
        resolvedFields: ["Front": "neko"]
    )
}

private func makeResponse(termKey: String) -> TextLookupResponse {
    let context = "neko"
    let request = TextLookupRequest(context: context)
    let range = context.startIndex ..< context.endIndex

    let group = GroupedSearchResults(
        termKey: termKey,
        expression: "neko",
        reading: "ねこ",
        dictionariesResults: [],
        pitchAccentResults: [],
        termTags: []
    )

    let styles = DisplayStyles(
        fontFamily: "Test",
        contentFontSize: 14,
        popupFontSize: 14,
        pitchDownstepNotationInHeaderEnabled: false,
        pitchResultsAreaCollapsedDisplay: false,
        pitchResultsAreaDownstepNotationEnabled: false,
        pitchResultsAreaDownstepPositionEnabled: false,
        pitchResultsAreaEnabled: false
    )

    return TextLookupResponse(
        request: request,
        results: [group],
        primaryResult: "neko",
        primaryResultSourceRange: range,
        styles: styles
    )
}

private func makeStateRequest(requestId: String, terms: [AnkiStateRequestTerm]) -> URLRequest {
    let body = AnkiStateRequest(requestId: requestId, terms: terms)
    let data = try? JSONEncoder().encode(body)
    var request = URLRequest(url: URL(string: "marureader-anki://state")!)
    request.httpMethod = "POST"
    request.httpBody = data
    return request
}

private func makeAddRequest(
    requestId: String,
    termKey: String,
    expression: String,
    reading: String,
    audioURL: String,
    selectionText: String? = nil,
    endpoint: String = "add"
) -> URLRequest {
    let body = AnkiAddRequest(
        requestId: requestId,
        termKey: termKey,
        expression: expression,
        reading: reading,
        audioURL: audioURL,
        selectionText: selectionText
    )
    let data = try? JSONEncoder().encode(body)
    var request = URLRequest(url: URL(string: "marureader-anki://\(endpoint)")!)
    request.httpMethod = "POST"
    request.httpBody = data
    return request
}

/// Collects the editor context the handler hands out for an edit request.
private actor EditRequestRecorder {
    private(set) var contexts: [AnkiNoteEditorContext] = []

    func record(_ context: AnkiNoteEditorContext) {
        contexts.append(context)
    }

    /// The edit handler records on a detached task, so give it a moment to arrive.
    func firstContext() async throws -> AnkiNoteEditorContext? {
        for _ in 0 ..< 50 where contexts.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        return contexts.first
    }
}

private func collectResponseBody(from handler: AnkiURLSchemeHandler, request: URLRequest) async throws -> Data {
    var data = Data()
    for try await result in handler.reply(for: request) {
        switch result {
        case let .data(chunk):
            data.append(chunk)
        case .response:
            break
        @unknown default:
            break
        }
    }
    return data
}
