import SwiftUI

struct AnnotationEditorView: View {
    @ObservedObject var viewModel: AnnotationEditorViewModel
    let onExported: (URL) -> Void

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            AnnotationCanvasView(viewModel: viewModel)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let error = viewModel.errorMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(error)
                        .font(.caption)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.red.opacity(0.08))
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onExitCommand {
            if viewModel.textDraft != nil {
                viewModel.cancelTextDraft()
            } else if viewModel.cropInteraction != .idle {
                viewModel.cancelCropInteraction()
            } else if viewModel.selectedTool == .crop {
                viewModel.leaveCropMode()
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            ForEach(AnnotationTool.allCases, id: \.self) { tool in
                Button {
                    viewModel.resolveTextDraft()
                    viewModel.cancelCropInteraction()
                    viewModel.selectedTool = tool
                } label: {
                    Label(toolName(tool), systemImage: toolIcon(tool))
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(viewModel.selectedTool == tool ? Color.accentColor : .secondary)
                .help(toolName(tool))
            }

            Divider().frame(height: 20)

            if viewModel.selectedTool != .crop && viewModel.selectedTool != .blur && viewModel.selectedTool != .text {
                colorPicker
            }

            if viewModel.selectedTool == .text {
                textControls
            } else if [.pencil, .rectangle, .arrow, .line].contains(viewModel.selectedTool) {
                strokeSlider
            }

            if viewModel.selectedTool == .rectangle {
                Toggle(isOn: $viewModel.shapeFillEnabled) {
                    Label("Fill", systemImage: "square.on.square")
                }
                .toggleStyle(.button)
                .help("Fill rectangle")
            }

            if viewModel.selectedTool == .blur {
                blurControls
            }

            Spacer()

            if viewModel.selectedTool == .crop {
                Button("Reset Crop") {
                    viewModel.resolveTextDraft()
                    viewModel.cancelCropInteraction()
                    viewModel.resetCrop()
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
            } else {
                Picker("Zoom", selection: Binding(
                    get: { viewModel.zoomMode },
                    set: { viewModel.resolveTextDraft(); viewModel.zoomMode = $0 }
                )) {
                    Text("Fit").tag(AnnotationZoomMode.fit)
                    Text("100%").tag(AnnotationZoomMode.actualSize)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 112)
            }

            Divider().frame(height: 20)

            Button {
                viewModel.resolveTextDraft()
                viewModel.undo()
            } label: {
                Label("Undo", systemImage: "arrow.uturn.backward")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .disabled(!viewModel.canUndo)
            .keyboardShortcut("z", modifiers: .command)
            .help("Undo (Cmd-Z)")

            Button {
                viewModel.resolveTextDraft()
                viewModel.redo()
            } label: {
                Label("Redo", systemImage: "arrow.uturn.forward")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .disabled(!viewModel.canRedo)
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .help("Redo (Cmd-Shift-Z)")

            if viewModel.isDirty {
                Button("Discard", role: .destructive) {
                    viewModel.discardChanges()
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.red)
            }

            Button("Done") {
                Task {
                    if let path = await viewModel.export() {
                        onExported(path)
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.isExporting)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var colorPicker: some View {
        HStack(spacing: 4) {
            ForEach(AnnotationColor.allCases, id: \.self) { color in
                Circle()
                    .fill(Color(nsColor: color.nsColor))
                    .frame(width: 18, height: 18)
                    .overlay(
                        Circle()
                            .stroke(viewModel.selectedColor == color ? Color.primary : Color.clear, lineWidth: 2)
                    )
                    .onTapGesture {
                        viewModel.resolveTextDraft()
                        viewModel.selectedColor = color
                    }
            }
        }
    }

    private var textControls: some View {
        HStack(spacing: 6) {
            Button {
                viewModel.textFontSize = max(12, viewModel.textFontSize - 2)
            } label: {
                Image(systemName: "minus")
                    .font(.caption)
            }
            .buttonStyle(.borderless)

            Text("\(Int(viewModel.textFontSize))")
                .font(.caption.monospacedDigit())
                .frame(width: 28)

            Button {
                viewModel.textFontSize = min(96, viewModel.textFontSize + 2)
            } label: {
                Image(systemName: "plus")
                    .font(.caption)
            }
            .buttonStyle(.borderless)

            Divider().frame(height: 20)
            colorPicker
        }
    }

    private var strokeSlider: some View {
        HStack(spacing: 6) {
            Image(systemName: "circle")
                .font(.caption)
            Slider(value: $viewModel.strokeWidth, in: 1...20, step: 1)
                .frame(width: 80)
            Image(systemName: "circle.fill")
                .font(.caption)
        }
    }

    private var blurControls: some View {
        HStack(spacing: 12) {
            VStack(spacing: 2) {
                Text("Size")
                    .font(.caption2)
                Slider(value: $viewModel.blurBrushSize, in: 10...100, step: 2)
                    .frame(width: 80)
            }
            VStack(spacing: 2) {
                Text("Strength")
                    .font(.caption2)
                Slider(value: $viewModel.blurStrength, in: 2...40, step: 1)
                    .frame(width: 80)
            }
        }
    }

    private func toolName(_ tool: AnnotationTool) -> String {
        switch tool {
        case .crop: return "Crop"
        case .pencil: return "Pencil"
        case .blur: return "Blur"
        case .rectangle: return "Rectangle"
        case .arrow: return "Arrow"
        case .line: return "Line"
        case .text: return "Text"
        }
    }

    private func toolIcon(_ tool: AnnotationTool) -> String {
        switch tool {
        case .crop: return "crop"
        case .pencil: return "pencil.tip"
        case .blur: return "circle.circle"
        case .rectangle: return "rectangle"
        case .arrow: return "arrow.up.right"
        case .line: return "line.diagonal"
        case .text: return "textformat"
        }
    }
}
