import AppKit

final class EditorContentViewController: NSViewController {
    private let sidebarViewController = OpenFilesSidebarViewController()
    private let tabBarController = EditorTabBarController()
    private let editorContainerView = NSView()
    private let statusBarView = EditorStatusBarView()
    private let fontSizeHUDView = FontSizeHUDView()
    private let resizeHandle = ResizeHandleView()
    private let sidebarResizer = OpenFilesSidebarResizer()
    private let documentStore: OpenDocumentsStore
    private let documentRouter: WorkspaceDocumentRouting
    private var sidebarWidthConstraint: NSLayoutConstraint?
    private var activeEditorCoordinator: ActiveEditorCoordinator?
    private var documentsObservation: ObservationToken?
    private var themeObservation: ObservationToken?
    private var activeDocumentSyntaxObservation: ObservationToken?
    private var parquetObservation: ObservationToken?
    private var documentState = OpenDocumentsStore.State(documents: [], activeDocument: nil)
    private var navigationHistory = WorkspaceNavigationHistory()
    private weak var displayedDocument: Document?
    private var isRestoringNavigation = false

    init(
        documentStore: OpenDocumentsStore,
        documentRouter: WorkspaceDocumentRouting
    ) {
        self.documentStore = documentStore
        self.documentRouter = documentRouter
        super.init(nibName: nil, bundle: nil)
    }

    convenience init() {
        self.init(documentStore: .shared, documentRouter: WorkspaceDocumentCoordinator.shared)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let contentView = FileDropContentView()
        contentView.dropDelegate = self
        view = contentView
        view.wantsLayer = true
        view.layer?.backgroundColor = AppColors.appBackground.cgColor

        addChild(sidebarViewController)

        let sidebarView = sidebarViewController.view
        sidebarView.translatesAutoresizingMaskIntoConstraints = false
        editorContainerView.translatesAutoresizingMaskIntoConstraints = false
        editorContainerView.wantsLayer = true
        editorContainerView.layer?.backgroundColor = AppColors.editorBackground.cgColor
        editorContainerView.layer?.masksToBounds = true
        activeEditorCoordinator = ActiveEditorCoordinator(parentViewController: self, containerView: editorContainerView)
        configureActiveEditorCoordinator()
        configureStatusBar()
        configureTabBar()
        resizeHandle.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(sidebarView)
        view.addSubview(editorContainerView)
        view.addSubview(tabBarController.view)
        view.addSubview(statusBarView)
        view.addSubview(fontSizeHUDView)
        view.addSubview(resizeHandle)

        let widthConstraint = sidebarView.widthAnchor.constraint(equalToConstant: sidebarResizer.storedWidth())
        // Below the window's own size, so the editor's minimum content width caps the sidebar instead of widening the window.
        widthConstraint.priority = NSLayoutConstraint.Priority(NSLayoutConstraint.Priority.windowSizeStayPut.rawValue - 1)
        sidebarWidthConstraint = widthConstraint

        NSLayoutConstraint.activate([
            sidebarView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            sidebarView.topAnchor.constraint(equalTo: view.topAnchor),
            sidebarView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            widthConstraint,
            sidebarView.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -OpenFilesSidebarResizer.minimumEditorWidth),

            tabBarController.view.leadingAnchor.constraint(equalTo: sidebarView.trailingAnchor),
            tabBarController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tabBarController.view.topAnchor.constraint(equalTo: view.topAnchor),
            tabBarController.view.heightAnchor.constraint(equalToConstant: EditorTabBarLayout.tabBarHeight),

            editorContainerView.leadingAnchor.constraint(equalTo: sidebarView.trailingAnchor),
            editorContainerView.topAnchor.constraint(equalTo: tabBarController.view.bottomAnchor),
            editorContainerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            editorContainerView.bottomAnchor.constraint(equalTo: statusBarView.topAnchor),

            statusBarView.leadingAnchor.constraint(equalTo: sidebarView.trailingAnchor),
            statusBarView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            statusBarView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            statusBarView.heightAnchor.constraint(equalToConstant: EditorStatusBarView.Layout.preferredHeight),

            fontSizeHUDView.centerXAnchor.constraint(equalTo: editorContainerView.centerXAnchor),
            fontSizeHUDView.bottomAnchor.constraint(equalTo: statusBarView.topAnchor, constant: -12),

            resizeHandle.centerXAnchor.constraint(equalTo: sidebarView.trailingAnchor),
            resizeHandle.topAnchor.constraint(equalTo: view.topAnchor),
            resizeHandle.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            resizeHandle.widthAnchor.constraint(equalToConstant: OpenFilesSidebarResizer.handleWidth),
        ])

        sidebarResizer.attach(to: resizeHandle, in: view, widthConstraint: widthConstraint)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        documentsObservation = documentStore.observe { [weak self] state in
            self?.documentState = state
            self?.syncWorkspace()
        }
        themeObservation = ThemeManager.shared.observe { [weak self] _ in
            self?.handleThemeDidChange()
        }
    }

    var activeEditor: EditorViewController? { activeEditorCoordinator?.activeEditor }

    func increaseEditorFontSize() {
        activeEditor?.increaseFontSize()
        showFontSizeHUD()
    }

    func decreaseEditorFontSize() {
        activeEditor?.decreaseFontSize()
        showFontSizeHUD()
    }

    func focusActiveEditor() {
        activeEditorCoordinator?.focusEditor()
    }

    var canGoBack: Bool { navigationHistory.canGoBack }
    var canGoForward: Bool { navigationHistory.canGoForward }

    func navigateBack() { navigate(backwards: true) }
    func navigateForward() { navigate(backwards: false) }

    private func navigate(backwards: Bool) {
        guard let document = documentState.activeDocument,
              let selection = activeEditorCoordinator?.navigationSelection else { return }
        let current = WorkspaceNavigationLocation(documentID: ObjectIdentifier(document), selection: selection)
        let location = backwards ? navigationHistory.goBack(from: current) : navigationHistory.goForward(from: current)
        guard let location,
              let target = documentState.documents.first(where: { ObjectIdentifier($0) == location.documentID }) else { return }
        isRestoringNavigation = true
        defer { isRestoringNavigation = false }
        documentRouter.present(document: target)
        activeEditor?.restoreNavigationSelection(location.selection)
    }

    func revealInStorages(_ document: Document) {
        guard let location = document.fileURL.flatMap({ S3DownloadCache.remoteLocation(for: $0) }) else { return }
        sidebarViewController.revealInStorages(location)
    }

    func setDocumentOpening(_ isOpening: Bool) {
        statusBarView.setDocumentOpening(isOpening)
    }

    private func configureTabBar() {
        tabBarController.onSelectDocument = { [weak self] document in
            self?.present(document)
        }
        tabBarController.onCloseDocument = { [weak self] document in
            self?.close(document)
        }
        tabBarController.onTogglePinDocument = { [weak self] document in
            guard let self else { return }
            documentStore.togglePinned(document)
            SessionRestorer.saveOpenFiles()
        }
        tabBarController.onCloseOtherDocuments = { [weak self] document in
            self?.closeAll(except: document)
        }
        tabBarController.onCloseAllDocuments = { [weak self] in
            self?.closeAll()
        }
        tabBarController.onRevealDocumentInStorages = { [weak self] document in
            self?.revealInStorages(document)
        }
        tabBarController.onCreateNewDocument = { [weak self] in
            self?.createNewTabFromTabBar()
        }
    }

    private func configureActiveEditorCoordinator() {
        activeEditorCoordinator?.onNavigationCheckpoint = { [weak self] document, before, after in
            guard let self, !isRestoringNavigation, before != after else { return }
            navigationHistory.record(WorkspaceNavigationLocation(documentID: ObjectIdentifier(document), selection: before))
        }
        activeEditorCoordinator?.onOpenURLs = { [weak self] urls in
            self?.openFileSystemURLs(urls)
        }
        activeEditorCoordinator?.onCursorPositionChanged = { [weak self] in
            self?.updateStatusBar()
        }
    }

    private func createNewTabFromTabBar() {
        documentRouter.createUntitledDocument()
    }

    private func configureStatusBar() {
        statusBarView.onSelectAutomaticSyntaxHighlighting = { [weak self] in
            self?.selectAutomaticSyntaxHighlighting()
        }
        statusBarView.onSelectSyntaxHighlightingOverride = { [weak self] language in
            self?.selectSyntaxHighlightingOverride(language)
        }
        updateStatusBar()
    }

    private func handleThemeDidChange() {
        applyTheme()
        updateStatusBar()
    }

    private func applyTheme() {
        view.layer?.backgroundColor = AppColors.appBackground.cgColor
        editorContainerView.layer?.backgroundColor = AppColors.editorBackground.cgColor
        tabBarController.refreshTheme()
        statusBarView.applyTheme()
        fontSizeHUDView.applyTheme()
    }

    private func showFontSizeHUD() {
        guard activeEditor != nil else { return }
        fontSizeHUDView.show(fontSize: EditorSettings.currentFontSize())
    }

    private func syncWorkspace() {
        if !isRestoringNavigation, let document = displayedDocument,
           document !== documentState.activeDocument,
           let selection = activeEditorCoordinator?.navigationSelection {
            navigationHistory.record(WorkspaceNavigationLocation(documentID: ObjectIdentifier(document), selection: selection))
        }
        navigationHistory.retainDocuments(Set(documentState.documents.map(ObjectIdentifier.init)))
        tabBarController.update(
            documents: documentState.documents,
            activeDocument: documentState.activeDocument
        )
        displayActiveDocumentIfNeeded()
        displayedDocument = documentState.activeDocument
    }

    private func present(_ document: Document) {
        documentRouter.present(document: document)
    }

    private func close(_ document: Document) {
        documentRouter.close(document: document)
    }

    private func closeAll(except documentToKeep: Document) {
        close(documentState.documents.filter { $0 !== documentToKeep && !documentStore.isPinned($0) })
    }

    private func closeAll() {
        close(documentState.documents)
    }

    private func close(_ documents: [Document]) {
        WorkspaceDocumentCoordinator.shared.close(documents: documents)
    }

    private func displayActiveDocumentIfNeeded() {
        let activeDocument = documentState.activeDocument
        observeActiveDocumentSyntaxHighlighting(activeDocument)
        activeEditorCoordinator?.display(document: activeDocument)
        updateStatusBar()
    }

    private func observeActiveDocumentSyntaxHighlighting(_ document: Document?) {
        activeDocumentSyntaxObservation?.cancel()
        parquetObservation?.cancel()
        parquetObservation = document?.parquetSession?.observe { [weak self] in self?.updateStatusBar() }
        activeDocumentSyntaxObservation = document?.observeSyntaxHighlightingChanges { [weak self] _ in
            self?.updateStatusBar()
        }
    }

    private func updateStatusBar() {
        if let session = documentState.activeDocument?.parquetSession {
            statusBarView.updateParquet(status: session.footerText)
            return
        }
        statusBarView.update(
            state: EditorStatusBarStateBuilder.makeState(
                document: documentState.activeDocument,
                cursorPosition: activeEditor?.currentCursorPosition()
            )
        )
    }

    private func selectAutomaticSyntaxHighlighting() {
        documentState.activeDocument?.setSyntaxLanguageOverride(nil)
    }

    private func selectSyntaxHighlightingOverride(_ language: SyntaxLanguage) {
        documentState.activeDocument?.setSyntaxLanguageOverride(language)
    }
}

extension EditorContentViewController: FileDropContentViewDelegate {
    func fileDropContentView(_ view: FileDropContentView, didReceiveFileSystemURLs urls: [URL]) {
        openFileSystemURLs(urls)
    }

    private func openFileSystemURLs(_ urls: [URL]) {
        OpenURLRouter.open(urls)
    }
}
