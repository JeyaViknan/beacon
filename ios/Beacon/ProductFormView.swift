import SwiftUI

/// Add or edit a product, as a sheet. Only the link is required; the rest has sensible defaults.
struct ProductFormView: View {
    /// The product being edited, or nil to add one.
    var editing: Product?
    var onSaved: (Product) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft = ProductDraft()
    @State private var errors: [ProductDraft.Field: String] = [:]
    @State private var serverError: String?
    @State private var saving = false
    @State private var showCheckSettings = false
    @State private var showNotes = false
    @FocusState private var linkFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent {
                        TextField("Link", text: $draft.checkUrl, prompt: Text(verbatim: "myapp.vercel.app"))
                            .keyboardType(.URL)
                            .textContentType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($linkFocused)
                    } label: {
                        FieldLabel("Link")
                    }
                    LabeledContent {
                        TextField("Name", text: $draft.name, prompt: Text(draft.siteName.isEmpty ? "Optional" : draft.siteName))
                    } label: {
                        FieldLabel("Name")
                    }
                    Picker("Kind", selection: $draft.kind) {
                        ForEach(Kind.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    footer(errors[.checkUrl] ?? errors[.name], hint: "Your site's address, like myapp.vercel.app. A health-check URL is even better.")
                }

                Section {
                    DisclosureGroup("Check and Alert Settings", isExpanded: $showCheckSettings) {
                        Picker("Method", selection: $draft.method) {
                            Text(verbatim: "GET").tag("GET")
                            Text(verbatim: "HEAD").tag("HEAD")
                        }
                        LabeledContent("Expected Status") {
                            TextField("Expected Status", text: $draft.expectedStatus)
                                .multilineTextAlignment(.trailing)
                                .textInputAutocapitalization(.never)
                        }
                        LabeledContent("Keyword") {
                            TextField("Keyword", text: $draft.keyword, prompt: Text(draft.method == "HEAD" ? "Needs GET" : "Optional"))
                                .multilineTextAlignment(.trailing)
                                .textInputAutocapitalization(.never)
                        }
                        Picker("Check Every", selection: $draft.intervalMin) {
                            Text("1 minute").tag(1)
                            Text("5 minutes").tag(5)
                        }
                        NumberRow(title: "Timeout", unit: "ms", value: $draft.timeoutMs)
                        Stepper("Down after \(draft.openAfter) failed", value: $draft.openAfter, in: 1...5)
                        Stepper("Up after \(draft.resolveAfter) passed", value: $draft.resolveAfter, in: 1...5)
                        NumberRow(title: "Slow Over", unit: "ms", value: $draft.latencyWarnMs)
                        LabeledContent("SLO Target") {
                            TextField("SLO Target", value: $draft.sloTarget, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                            Text(verbatim: "%").foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    footer(firstError(of: [.expectedStatus, .keyword, .timeoutMs, .latencyWarnMs, .sloTarget]), hint: nil)
                }

                Section {
                    DisclosureGroup("Notes and Links", isExpanded: $showNotes) {
                        TextField("Note", text: $draft.note, prompt: Text("What it is, in your words"), axis: .vertical)
                            .lineLimit(2...4)
                        LabeledContent("Live Site") {
                            TextField("Live Site", text: $draft.liveUrl, prompt: Text("Optional"))
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        LabeledContent("GitHub") {
                            TextField("GitHub", text: $draft.githubUrl, prompt: Text("Optional"))
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        LabeledContent("Stack") {
                            TextField("Stack", text: $draft.stack, prompt: Text("React, AWS Lambda"))
                                .textInputAutocapitalization(.never)
                        }
                        NumberRow(title: "Sort Order", unit: nil, value: $draft.sortOrder)
                    }
                } footer: {
                    footer(firstError(of: [.note, .liveUrl, .githubUrl, .stack, .sortOrder]), hint: nil)
                }

                if let serverError {
                    Section { ErrorRow(message: serverError) }
                }
            }
            .navigationTitle(editing == nil ? "Add Product" : "Edit Product")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editing == nil ? "Add and Check" : "Save", systemImage: "checkmark", role: .confirm) {
                        Task { await save() }
                    }
                    .disabled(saving)
                }
            }
            .interactiveDismissDisabled(saving)
            .onAppear {
                if let editing {
                    draft = ProductDraft(editing)
                    showCheckSettings = true
                    showNotes = true
                } else {
                    linkFocused = true
                }
            }
        }
    }

    @ViewBuilder
    private func footer(_ error: String?, hint: String?) -> some View {
        if let error {
            Text(error).foregroundStyle(.red)
        } else if let hint {
            Text(hint)
        }
    }

    private func firstError(of fields: [ProductDraft.Field]) -> String? {
        fields.lazy.compactMap { errors[$0] }.first
    }

    private func save() async {
        errors = draft.validate()
        if errors.keys.contains(where: { [.expectedStatus, .keyword, .timeoutMs, .latencyWarnMs, .sloTarget].contains($0) }) {
            showCheckSettings = true
        }
        if errors.keys.contains(where: { [.note, .liveUrl, .githubUrl, .stack, .sortOrder].contains($0) }) {
            showNotes = true
        }
        guard errors.isEmpty else { return }
        saving = true
        defer { saving = false }
        do {
            let saved: Product
            if let editing {
                saved = try await API.shared.send("PATCH", "/products/\(editing.id)", body: draft.input)
            } else {
                saved = try await API.shared.send("POST", "/products", body: draft.input)
            }
            onSaved(saved)
            dismiss()
        } catch let error as APIError where error.code == "url_not_allowed" {
            errors[.checkUrl] = "Beacon won't check this address: \(error.message)"
        } catch {
            serverError = error.localizedDescription
        }
    }
}

/// Same-width labels, so the Link and Name fields line up like a Contacts card.
private struct FieldLabel: View {
    var title: LocalizedStringKey
    init(_ title: LocalizedStringKey) { self.title = title }
    var body: some View { Text(title).frame(width: 56, alignment: .leading) }
}

private struct NumberRow: View {
    var title: LocalizedStringKey
    var unit: String?
    @Binding var value: Int

    var body: some View {
        LabeledContent(title) {
            TextField(title, value: $value, format: .number.grouping(.never))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
            if let unit { Text(verbatim: unit).foregroundStyle(.secondary) }
        }
    }
}
