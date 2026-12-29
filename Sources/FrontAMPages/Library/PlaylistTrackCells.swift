import FrontAMCore
import SwiftUI
import UIKit

private final class AccessibleTrackTitle: UILabel {
    var play: (() -> Bool)?

    override func accessibilityActivate() -> Bool {
        play?() ?? false
    }
}

private func formattedTrackDuration(_ seconds: Int) -> String? {
    guard seconds > 0 else { return nil }
    let hours = seconds / 3600
    let minutes = (seconds % 3600) / 60
    let secs = seconds % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, secs)
    }
    return String(format: "%d:%02d", minutes, secs)
}

final class PlaylistTrackCell: UICollectionViewListCell {
    private var usesDetailInk = false

    func setUsesDetailInk(_ enabled: Bool) {
        usesDetailInk = enabled
        downloadBadge.usesDetailInk = enabled
        setNeedsUpdateConfiguration()
    }

    private let favoriteStar = UIImageView()
    private let artworkContainer = UIView()
    private let artworkCover = UIView()
    private var coverWidth: NSLayoutConstraint?
    private var coverHeight: NSLayoutConstraint?
    private let placeholderView = UIView()
    private let placeholderIcon = UIImageView()
    private let placeholderMusicNoteView = UIImageView()
    private let artworkImageView = UIImageView()
    private let playbackOverlay = UIView()
    private let spectrumView = SpectrumBarsView()
    private var spectrumDisplayed = false
    func setSpectrumDisplayed(_ displayed: Bool) {
        spectrumDisplayed = displayed
        if !displayed { spectrumView.active = false }
    }
    private let titleLabel = AccessibleTrackTitle()
    private let subtitleLabel = UILabel()
    private let wideArtistLabel = UILabel()
    private let wideAlbumLabel = UILabel()
    private let durationLabel = UILabel()
    private let textStack = UIStackView()
    private let titleTrailingGuide = UILayoutGuide()
    private let artistTrailingGuide = UILayoutGuide()
    private enum LayoutMode: Equatable { case compact, wideStacked, wideTable }
    private var compactConstraints: [NSLayoutConstraint] = []
    private var wideStackedConstraints: [NSLayoutConstraint] = []
    private var wideTableConstraints: [NSLayoutConstraint] = []
    private var activeLayoutMode: LayoutMode?
    private var showsWideColumns = false
    private var accessibilityLayoutEnabled = false
    private let downloadBadge = PlaylistDownloadBadgeView()
    private let moreButton = UIButton(type: .system)
    private var isPreparingPlayback = false
    private lazy var playbackPreparationIndicator: UIActivityIndicatorView = {
        let indicator = UIActivityIndicatorView(style: .medium)
        indicator.backgroundColor = .systemBackground.withAlphaComponent(0.9)
        indicator.layer.cornerRadius = 15
        indicator.translatesAutoresizingMaskIntoConstraints = false
        indicator.isUserInteractionEnabled = false
        artworkContainer.addSubview(indicator)
        NSLayoutConstraint.activate([
            indicator.centerXAnchor.constraint(equalTo: artworkContainer.centerXAnchor),
            indicator.centerYAnchor.constraint(equalTo: artworkContainer.centerYAnchor),
            indicator.widthAnchor.constraint(equalToConstant: 30),
            indicator.heightAnchor.constraint(equalToConstant: 30)
        ])
        return indicator
    }()

    private var song: LibrarySongItem?
    private var downloads: (any FrontAMDownloadSource)?
    private var loadAction = ArtworkLoadAction()
    private var menuProvider: () -> UIMenu = { UIMenu(children: []) }
    private var artworkGeneration = 0
    private var downloadObservationToken = 0
    private var appliedArtwork: Artwork?
    private var observedArtworkIdentity: ObjectIdentifier?
    private var artworkObservationToken = 0
    private var artworkLoadTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        automaticallyUpdatesBackgroundConfiguration = false

        let starConfig = UIImage.SymbolConfiguration(pointSize: 9, weight: .regular)
        favoriteStar.image = UIImage(systemName: "star.fill", withConfiguration: starConfig)
        favoriteStar.contentMode = .center
        favoriteStar.translatesAutoresizingMaskIntoConstraints = false
        favoriteStar.isHidden = true
        contentView.addSubview(favoriteStar)

        artworkContainer.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(artworkContainer)

        artworkCover.clipsToBounds = true
        artworkCover.layer.borderColor = UIColor.black.withAlphaComponent(0.06).cgColor
        artworkCover.translatesAutoresizingMaskIntoConstraints = false
        artworkContainer.addSubview(artworkCover)

        placeholderView.backgroundColor = MusicArtworkPlaceholderAssets.cardUIColor
        placeholderView.translatesAutoresizingMaskIntoConstraints = false
        artworkCover.addSubview(placeholderView)

        placeholderIcon.tintColor = .tertiaryLabel
        placeholderIcon.contentMode = .scaleAspectFit
        placeholderIcon.translatesAutoresizingMaskIntoConstraints = false
        placeholderView.addSubview(placeholderIcon)

        placeholderMusicNoteView.image = MusicArtworkPlaceholderAssets.noteTemplateImage(side: 48)
        placeholderMusicNoteView.tintColor = MusicArtworkPlaceholderAssets.noteUIColor
        placeholderMusicNoteView.contentMode = .scaleAspectFit
        placeholderMusicNoteView.translatesAutoresizingMaskIntoConstraints = false
        placeholderView.addSubview(placeholderMusicNoteView)

        artworkImageView.contentMode = .scaleAspectFill
        artworkImageView.clipsToBounds = true
        artworkImageView.translatesAutoresizingMaskIntoConstraints = false
        artworkCover.addSubview(artworkImageView)

        playbackOverlay.backgroundColor = UIColor.black.withAlphaComponent(0.4)
        playbackOverlay.isHidden = true
        playbackOverlay.translatesAutoresizingMaskIntoConstraints = false
        artworkCover.addSubview(playbackOverlay)

        spectrumView.barColor = .white
        spectrumView.translatesAutoresizingMaskIntoConstraints = false
        playbackOverlay.addSubview(spectrumView)

        titleLabel.font = .preferredFont(forTextStyle: .callout)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = .label
        titleLabel.isAccessibilityElement = true
        titleLabel.accessibilityTraits = .button
        subtitleLabel.isAccessibilityElement = false

        subtitleLabel.font = .preferredFont(forTextStyle: .footnote)
        subtitleLabel.adjustsFontForContentSizeCategory = true

        wideArtistLabel.font = .preferredFont(forTextStyle: .subheadline)
        wideArtistLabel.adjustsFontForContentSizeCategory = true
        wideArtistLabel.numberOfLines = 1
        wideArtistLabel.lineBreakMode = .byTruncatingTail
        wideArtistLabel.isAccessibilityElement = false
        wideArtistLabel.isHidden = true
        wideArtistLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(wideArtistLabel)

        wideAlbumLabel.font = .preferredFont(forTextStyle: .subheadline)
        wideAlbumLabel.adjustsFontForContentSizeCategory = true
        wideAlbumLabel.numberOfLines = 1
        wideAlbumLabel.lineBreakMode = .byTruncatingTail
        wideAlbumLabel.isAccessibilityElement = false
        wideAlbumLabel.isHidden = true
        wideAlbumLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(wideAlbumLabel)

        let footnoteMetrics = UIFontMetrics(forTextStyle: .footnote)
        let baseFootnoteSize = UIFont.preferredFont(forTextStyle: .footnote).pointSize
        durationLabel.font = footnoteMetrics.scaledFont(for: .monospacedDigitSystemFont(ofSize: baseFootnoteSize, weight: .regular))
        durationLabel.adjustsFontForContentSizeCategory = true
        durationLabel.textAlignment = .right
        durationLabel.isAccessibilityElement = false
        durationLabel.isHidden = true
        durationLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        durationLabel.setContentHuggingPriority(.required, for: .horizontal)
        durationLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(durationLabel)

        contentView.addLayoutGuide(titleTrailingGuide)
        contentView.addLayoutGuide(artistTrailingGuide)

        textStack.axis = .vertical
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.addArrangedSubview(titleLabel)
        textStack.addArrangedSubview(subtitleLabel)
        contentView.addSubview(textStack)

        downloadBadge.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(downloadBadge)

        let moreConfig = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        moreButton.setImage(UIImage(systemName: "ellipsis", withConfiguration: moreConfig), for: .normal)
        moreButton.showsMenuAsPrimaryAction = true
        moreButton.accessibilityLabel = pageText("更多")
        moreButton.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(moreButton)

        moreButton.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in
            completion(self?.menuProvider().children ?? [])
        }])
        moreButton.isAccessibilityElement = true

        let starCenterConstraint = favoriteStar.centerXAnchor.constraint(equalTo: artworkContainer.leadingAnchor, constant: -10.5)
        let artworkTop = artworkContainer.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 4)
        let artworkBottom = artworkContainer.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -4)
        let textTop = textStack.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 4)
        let textBottom = textStack.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -4)

        let coverWidth = artworkCover.widthAnchor.constraint(equalToConstant: 48)
        let coverHeight = artworkCover.heightAnchor.constraint(equalToConstant: 48)
        self.coverWidth = coverWidth
        self.coverHeight = coverHeight

        NSLayoutConstraint.activate([
            artworkCover.centerXAnchor.constraint(equalTo: artworkContainer.centerXAnchor),
            artworkCover.centerYAnchor.constraint(equalTo: artworkContainer.centerYAnchor),
            coverWidth, coverHeight,

            artworkContainer.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            artworkContainer.widthAnchor.constraint(equalToConstant: 48),
            artworkContainer.heightAnchor.constraint(equalToConstant: 48),
            artworkTop, artworkBottom,

            starCenterConstraint,
            favoriteStar.centerYAnchor.constraint(equalTo: artworkContainer.centerYAnchor),
            favoriteStar.widthAnchor.constraint(equalToConstant: 10),
            favoriteStar.heightAnchor.constraint(equalToConstant: 12),

            placeholderView.leadingAnchor.constraint(equalTo: artworkCover.leadingAnchor),
            placeholderView.trailingAnchor.constraint(equalTo: artworkCover.trailingAnchor),
            placeholderView.topAnchor.constraint(equalTo: artworkCover.topAnchor),
            placeholderView.bottomAnchor.constraint(equalTo: artworkCover.bottomAnchor),

            placeholderIcon.centerXAnchor.constraint(equalTo: placeholderView.centerXAnchor),
            placeholderIcon.centerYAnchor.constraint(equalTo: placeholderView.centerYAnchor),
            placeholderIcon.widthAnchor.constraint(equalToConstant: 18),
            placeholderIcon.heightAnchor.constraint(equalToConstant: 18),

            placeholderMusicNoteView.leadingAnchor.constraint(equalTo: placeholderView.leadingAnchor),
            placeholderMusicNoteView.trailingAnchor.constraint(equalTo: placeholderView.trailingAnchor),
            placeholderMusicNoteView.topAnchor.constraint(equalTo: placeholderView.topAnchor),
            placeholderMusicNoteView.bottomAnchor.constraint(equalTo: placeholderView.bottomAnchor),

            artworkImageView.leadingAnchor.constraint(equalTo: artworkCover.leadingAnchor),
            artworkImageView.trailingAnchor.constraint(equalTo: artworkCover.trailingAnchor),
            artworkImageView.topAnchor.constraint(equalTo: artworkCover.topAnchor),
            artworkImageView.bottomAnchor.constraint(equalTo: artworkCover.bottomAnchor),

            playbackOverlay.leadingAnchor.constraint(equalTo: artworkCover.leadingAnchor),
            playbackOverlay.trailingAnchor.constraint(equalTo: artworkCover.trailingAnchor),
            playbackOverlay.topAnchor.constraint(equalTo: artworkCover.topAnchor),
            playbackOverlay.bottomAnchor.constraint(equalTo: artworkCover.bottomAnchor),

            spectrumView.centerXAnchor.constraint(equalTo: playbackOverlay.centerXAnchor),
            spectrumView.centerYAnchor.constraint(equalTo: playbackOverlay.centerYAnchor),
            spectrumView.widthAnchor.constraint(equalToConstant: 16),
            spectrumView.heightAnchor.constraint(equalToConstant: 20),

            textStack.leadingAnchor.constraint(equalTo: artworkContainer.trailingAnchor, constant: 12),
            textStack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            textTop, textBottom,

            moreButton.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            moreButton.widthAnchor.constraint(equalToConstant: 44),
            moreButton.heightAnchor.constraint(equalToConstant: 44),

            downloadBadge.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
        ])

        let titleGuideWidth = titleTrailingGuide.widthAnchor.constraint(equalTo: contentView.widthAnchor, multiplier: 0.39)
        titleGuideWidth.priority = UILayoutPriority(999)
        let artistGuideWidth = artistTrailingGuide.widthAnchor.constraint(equalTo: contentView.widthAnchor, multiplier: 0.63)
        artistGuideWidth.priority = UILayoutPriority(999)

        compactConstraints = [
            artworkContainer.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            moreButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -6),
            downloadBadge.trailingAnchor.constraint(equalTo: moreButton.leadingAnchor, constant: 2),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: downloadBadge.leadingAnchor, constant: -8),
        ]

        wideStackedConstraints = [
            artworkContainer.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 28),
            moreButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -15),

            durationLabel.trailingAnchor.constraint(equalTo: moreButton.leadingAnchor, constant: -6),
            durationLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),

            downloadBadge.trailingAnchor.constraint(equalTo: durationLabel.leadingAnchor, constant: -8),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: downloadBadge.leadingAnchor, constant: -12),
        ]

        wideTableConstraints = [
            artworkContainer.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 28),
            moreButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -15),

            titleTrailingGuide.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            titleGuideWidth,
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: titleTrailingGuide.trailingAnchor, constant: -16),

            artistTrailingGuide.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            artistGuideWidth,

            wideArtistLabel.leadingAnchor.constraint(equalTo: titleTrailingGuide.trailingAnchor),
            wideArtistLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            wideArtistLabel.trailingAnchor.constraint(lessThanOrEqualTo: artistTrailingGuide.trailingAnchor, constant: -16),

            wideAlbumLabel.leadingAnchor.constraint(equalTo: artistTrailingGuide.trailingAnchor),
            wideAlbumLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            wideAlbumLabel.trailingAnchor.constraint(lessThanOrEqualTo: downloadBadge.leadingAnchor, constant: -12),

            durationLabel.trailingAnchor.constraint(equalTo: moreButton.leadingAnchor, constant: -6),
            durationLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),

            downloadBadge.trailingAnchor.constraint(equalTo: durationLabel.leadingAnchor, constant: -8),
        ]

        applyLayoutMode(force: true)

        registerForTraitChanges([UITraitHorizontalSizeClass.self, UITraitPreferredContentSizeCategory.self]) { [weak self] (_: PlaylistTrackCell, _: UITraitCollection) in
            self?.applyLayoutMode(force: false)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let previousMode = activeLayoutMode
        applyLayoutMode(force: false)
        if activeLayoutMode != previousMode {
            super.layoutSubviews()
        }
    }

    private func applyLayoutMode(force: Bool) {
        let isAccessibility = accessibilityLayoutEnabled || traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let hasWideColumnWidth = bounds.width == 0 || bounds.width >= 580
        let mode: LayoutMode
        if traitCollection.horizontalSizeClass == .regular && !isAccessibility {
            mode = (showsWideColumns && hasWideColumnWidth) ? .wideTable : .wideStacked
        } else {
            mode = .compact
        }
        guard force || activeLayoutMode != mode else { return }
        activeLayoutMode = mode

        NSLayoutConstraint.deactivate(compactConstraints)
        NSLayoutConstraint.deactivate(wideStackedConstraints)
        NSLayoutConstraint.deactivate(wideTableConstraints)
        switch mode {
        case .compact:
            NSLayoutConstraint.activate(compactConstraints)
        case .wideStacked:
            NSLayoutConstraint.activate(wideStackedConstraints)
        case .wideTable:
            NSLayoutConstraint.activate(wideTableConstraints)
        }

        let isWideTable = mode == .wideTable
        let showsDuration = mode != .compact
        subtitleLabel.isHidden = isWideTable
        wideArtistLabel.isHidden = !isWideTable
        wideAlbumLabel.isHidden = !isWideTable
        let durationText = song.flatMap { formattedTrackDuration($0.duration) }
        durationLabel.text = showsDuration ? durationText : nil
        durationLabel.isHidden = !showsDuration || durationText == nil
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        artworkGeneration &+= 1
        appliedArtwork = nil
        observedArtworkIdentity = nil
        downloadObservationToken &+= 1
        artworkLoadTask?.cancel()
        artworkLoadTask = nil
        displayArtwork(nil)
        playbackOverlay.isHidden = true
        setSpectrumDisplayed(false)
        setPreparingPlayback(false)
        song = nil
        titleLabel.play = nil
        titleLabel.accessibilityIdentifier = nil
        downloads = nil
    }

    func configure(song: LibrarySongItem,
                   cornerRadius: CGFloat,
                   subtitleColor: UIColor,
                   favoriteColor: UIColor,
                   downloadColor: UIColor,
                   moreColor: UIColor,
                   isCurrent: Bool,
                   isPlayingActive: Bool,
                   analyzer: (any FrontAMSpectrumSource)? = nil,
                   samples: @escaping () -> [Float],
                   downloads: (any FrontAMDownloadSource)?,
                   accessibilityLayout: Bool,
                   showsWideColumns: Bool = false,
                   play: @escaping () -> Bool,
                   loadAction: ArtworkLoadAction,
                   menuProvider: @escaping () -> UIMenu) {
        let sameSong = self.song?.id == song.id
        self.song = song
        self.downloads = downloads
        self.loadAction = loadAction
        self.menuProvider = menuProvider
        self.showsWideColumns = showsWideColumns

        let scale = max(1, traitCollection.displayScale)
        artworkCover.layer.cornerRadius = cornerRadius
        artworkCover.layer.borderWidth = 1 / scale
        playbackOverlay.layer.cornerRadius = cornerRadius

        let isAccessibility = accessibilityLayout || traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        accessibilityLayoutEnabled = accessibilityLayout
        downloadBadge.usesAccessibilityLayout = isAccessibility
        titleLabel.numberOfLines = isAccessibility ? 0 : 1
        subtitleLabel.numberOfLines = isAccessibility ? 0 : 1
        titleLabel.text = song.title
        titleLabel.textColor = song.unavailabilityReason == nil ? .label : .secondaryLabel
        let secondaryText = song.unavailabilityReason ?? song.artist
        subtitleLabel.text = secondaryText
        subtitleLabel.textColor = subtitleColor
        wideArtistLabel.text = secondaryText
        wideArtistLabel.textColor = subtitleColor
        wideAlbumLabel.text = song.album
        wideAlbumLabel.textColor = subtitleColor
        durationLabel.textColor = subtitleColor

        applyLayoutMode(force: true)

        favoriteStar.isHidden = !song.isFavorite
        favoriteStar.tintColor = favoriteColor
        moreButton.tintColor = moreColor
        downloadBadge.secondaryColor = downloadColor
        isAccessibilityElement = false
        let label = CollectionTrackUI.songAccessibilityLabel(for: song)
        accessibilityLabel = label
        titleLabel.accessibilityLabel = label
        titleLabel.accessibilityIdentifier = "library.track.\(song.id)"
        titleLabel.play = play

        updatePlaybackState(isCurrent: isCurrent, isActive: isPlayingActive, analyzer: analyzer, samples: samples)
        applyArtwork(song.rowArtworkSnapshot, retainingImage: sameSong)
        setNeedsUpdateProperties()
        observeDownloads()
        setNeedsUpdateConfiguration()
    }

    func setPreparingPlayback(_ preparing: Bool) {
        guard isPreparingPlayback != preparing else { return }
        isPreparingPlayback = preparing
        titleLabel.accessibilityValue = preparing ? pageText("正在准备播放") : nil
        if preparing { playbackPreparationIndicator.startAnimating() }
        else { playbackPreparationIndicator.stopAnimating() }
    }

    func updatePlaybackState(isCurrent: Bool, isActive: Bool, analyzer: (any FrontAMSpectrumSource)? = nil, samples: @escaping () -> [Float]) {
        spectrumView.analyzer = analyzer
        playbackOverlay.isHidden = !isCurrent
        if isCurrent {
            spectrumView.samples = samples
            spectrumView.active = isActive && spectrumDisplayed
        } else {
            spectrumView.active = false
            spectrumView.stop()
        }
    }

    var palette: CollectionPagePalette? {
        didSet { if oldValue != palette { setNeedsUpdateConfiguration() } }
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)
        backgroundConfiguration = CollectionTrackUI.translucentCellBackground(for: self, state: state, traitCollection: traitCollection, palette: palette)
        guard let palette, usesDetailInk else { return }
        let row = palette.rowPalette(for: state)
        subtitleLabel.textColor = row.secondary
        wideArtistLabel.textColor = row.secondary
        wideAlbumLabel.textColor = row.secondary
        durationLabel.textColor = row.secondary
        favoriteStar.tintColor = row.icon
        moreButton.tintColor = row.icon
        downloadBadge.secondaryColor = row.icon
    }

    func rebindArtwork(to latest: LibrarySongItem) {
        guard song?.id == latest.id, song?.artworkIdentity != latest.artworkIdentity else { return }
        song = latest
        setNeedsUpdateProperties()
    }

    override func updateProperties() {
        super.updateProperties()
        // Bind from the cell's update pass so the enclosing list doesn't observe this resource.
        guard let identity = song?.artworkIdentity, identity != observedArtworkIdentity else { return }
        observedArtworkIdentity = identity
        observeArtwork(afterPublication: false)
    }

    private func observeArtwork(afterPublication: Bool) {
        guard let song else { return }
        let identity = song.artworkIdentity
        artworkObservationToken &+= 1
        let token = artworkObservationToken
        let artwork = withObservationTracking { song.artwork } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.artworkObservationToken == token, self.song?.artworkIdentity == identity else { return }
                self.observeArtwork(afterPublication: true)
            }
        }
        if afterPublication || artwork != appliedArtwork {
            applyArtwork(artwork, retainingImage: true)
        }
    }

    private func applyArtwork(_ artwork: Artwork, retainingImage: Bool) {
        appliedArtwork = artwork
        artworkGeneration &+= 1
        let generation = artworkGeneration
        artworkLoadTask?.cancel()
        artworkLoadTask = nil

        let pixels = FrontAMArtworkSize.pixelSize(48 * max(1, traitCollection.displayScale))
        if !retainingImage { displayArtwork(nil) }
        switch artwork {
        case .favorites:
            placeholderView.backgroundColor = UIColor(Artwork.favoritesBackground)
            placeholderIcon.image = UIImage(systemName: "star.fill")
            placeholderIcon.tintColor = UIColor(Artwork.favoritesRed)
            placeholderIcon.isHidden = false
            placeholderMusicNoteView.isHidden = true
            displayArtwork(nil)
        case .playlist:
            configureSymbolPlaceholder(symbol: "music.note.list")
            displayArtwork(nil)
        case .missing, .folder:
            configureMusicNotePlaceholder()
            displayArtwork(nil)
        case .deferred(let loadID, let kind):
            if kind == .playlist {
                configureSymbolPlaceholder(symbol: "music.note.list")
            } else {
                configureMusicNotePlaceholder()
            }
            if let cached = loadAction.provider.cachedResolved(loadID, pixels: pixels) {
                displayArtwork(cached, fadeFromPlaceholder: retainingImage)
                return
            }
            if let resolved = loadAction.provider.resolvedURL(for: loadID) {
                artworkLoadTask = Task { [weak self] in
                    let loaded = await self?.loadFileImage(resolved, pixels: pixels, generation: generation) ?? true
                    guard !loaded, !Task.isCancelled else { return }
                    if let file = await self?.loadAction.resolve?(loadID) {
                        guard !Task.isCancelled else { return }
                        self?.loadAction.provider.registerResolvedArtwork(loadID, url: file)
                        _ = await self?.loadFileImage(file, pixels: pixels, generation: generation)
                        return
                    }
                    guard !Task.isCancelled else { return }
                    self?.loadAction(loadID)
                }
                return
            }
            guard let resolve = loadAction.resolve else {
                loadAction(loadID)
                return
            }
            artworkLoadTask = Task { [weak self] in
                if let file = await resolve(loadID) {
                    guard !Task.isCancelled else { return }
                    self?.loadAction.provider.registerResolvedArtwork(loadID, url: file)
                    await self?.loadFileImage(file, pixels: pixels, generation: generation)
                    return
                }
                guard !Task.isCancelled else { return }
                self?.loadAction(loadID)
            }
        case .file(let url):
            configureMusicNotePlaceholder()
            if let cached = loadAction.provider.cached(url, pixels: pixels) {
                displayArtwork(cached, fadeFromPlaceholder: retainingImage)
                return
            }
            artworkLoadTask = Task { [weak self] in
                await self?.loadFileImage(url, pixels: pixels, generation: generation)
            }
        case .image(let swiftUIImage):
            configureMusicNotePlaceholder()
            let renderer = ImageRenderer(content: swiftUIImage.resizable().scaledToFill().frame(width: 48, height: 48))
            renderer.scale = max(1, traitCollection.displayScale)
            displayArtwork(renderer.uiImage, fadeFromPlaceholder: retainingImage)
        }
    }

    private func configureMusicNotePlaceholder() {
        placeholderView.backgroundColor = MusicArtworkPlaceholderAssets.cardUIColor
        placeholderIcon.isHidden = true
        placeholderMusicNoteView.isHidden = false
    }

    private func configureSymbolPlaceholder(symbol: String) {
        placeholderView.backgroundColor = .secondarySystemFill
        placeholderIcon.image = UIImage(systemName: symbol)
        placeholderIcon.tintColor = .tertiaryLabel
        placeholderIcon.isHidden = false
        placeholderMusicNoteView.isHidden = true
    }

    @discardableResult
    private func loadFileImage(_ url: URL, pixels: Int, generation: Int) async -> Bool {
        let image = await loadAction.provider.loadThumbnail(url, pixels: pixels)
        guard !Task.isCancelled, artworkGeneration == generation else { return true }
        guard let image else { return false }
        displayArtwork(image, fadeFromPlaceholder: true)
        return true
    }

    private func displayArtwork(_ image: UIImage?, fadeFromPlaceholder: Bool = false) {
        guard artworkImageView.image !== image else { return }
        let fade = fadeFromPlaceholder && artworkImageView.image == nil && image != nil
            && window != nil && !traitCollection.accessibilityContrast.isHigh
            && !UIAccessibility.isReduceMotionEnabled
        artworkImageView.layer.removeAnimation(forKey: "opacity")
        artworkImageView.image = image
        let size = image?.size ?? CGSize(width: 1, height: 1)
        let longSide = max(size.width, size.height, 1)
        coverWidth?.constant = 48 * size.width / longSide
        coverHeight?.constant = 48 * size.height / longSide
        placeholderView.isHidden = image != nil && !fade
        artworkImageView.alpha = fade ? 0 : 1
        if fade {
            UIView.animate(withDuration: 0.2) {
                self.artworkImageView.alpha = 1
            } completion: { finished in
                if finished && self.artworkImageView.image === image {
                    self.placeholderView.isHidden = true
                }
            }
        }
    }

    private func observeDownloads() {
        downloadObservationToken &+= 1
        let token = downloadObservationToken
        guard let song else {
            downloadBadge.configure(state: nil, visible: false, onTap: nil)
            return
        }
        guard let downloads, song.isOnline || downloads.managedSongIDs.contains(song.id) else {
            downloadBadge.configure(state: nil, visible: false, onTap: nil)
            return
        }
        let state = withObservationTracking {
            downloads.state(of: song.id)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.downloadObservationToken == token else { return }
                self.observeDownloads()
            }
        }
        downloadBadge.configure(state: state, visible: state != nil) { [weak self] in
            guard let self, let song = self.song, let downloads = self.downloads else { return }
            if case .failed = state {
                guard downloads.isDownloadable(song) else { return }
                downloads.download([song])
            } else if state?.isActive == true {
                downloads.stop([song])
            }
        }
    }
}

private extension UIAccessibilityContrast {
    var isHigh: Bool { self == .high }
}

private final class PlaylistDownloadBadgeView: UIView {
    var usesDetailInk = false {
        didSet { if oldValue != usesDetailInk { updateIndicatorColors() } }
    }
    var secondaryColor: UIColor = UIColor.label.withAlphaComponent(0.26) {
        didSet {
            imageView.tintColor = secondaryColor
            if usesDetailInk { updateIndicatorColors() }
        }
    }
    private let button = UIButton(type: .system)
    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let ringView = UIView()
    private let trackLayer = CAShapeLayer()
    private let progressLayer = CAShapeLayer()
    private var widthConstraint: NSLayoutConstraint!
    private var tapHandler: (() -> Void)?
    var usesAccessibilityLayout = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        widthConstraint = widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            widthConstraint,
            heightAnchor.constraint(equalToConstant: 44)
        ])

        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = false
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)

        spinner.transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
        spinner.isUserInteractionEnabled = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        addSubview(spinner)

        ringView.translatesAutoresizingMaskIntoConstraints = false
        ringView.isUserInteractionEnabled = false
        ringView.isHidden = true
        ringView.clipsToBounds = true
        addSubview(ringView)
        let path = UIBezierPath(arcCenter: CGPoint(x: 7, y: 7), radius: 6,
                                startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: true).cgPath
        trackLayer.path = path
        progressLayer.path = path
        trackLayer.fillColor = UIColor.clear.cgColor
        trackLayer.lineWidth = 1.7
        trackLayer.strokeColor = UIColor.label.withAlphaComponent(0.3).cgColor
        ringView.layer.addSublayer(trackLayer)

        progressLayer.fillColor = UIColor.clear.cgColor
        progressLayer.lineWidth = 1.7
        progressLayer.lineCap = .round
        progressLayer.strokeColor = UIColor.label.cgColor
        progressLayer.strokeEnd = 0
        ringView.layer.addSublayer(progressLayer)

        button.addAction(UIAction { _ in LibraryHaptics.prepareImpact() }, for: .touchDown)
        button.addAction(UIAction { [weak self] _ in self?.tapHandler?() }, for: .touchUpInside)
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)

        NSLayoutConstraint.activate([
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 14),
            imageView.heightAnchor.constraint(equalToConstant: 14),

            ringView.leadingAnchor.constraint(equalTo: imageView.leadingAnchor),
            ringView.trailingAnchor.constraint(equalTo: imageView.trailingAnchor),
            ringView.topAnchor.constraint(equalTo: imageView.topAnchor),
            ringView.bottomAnchor.constraint(equalTo: imageView.bottomAnchor),

            spinner.trailingAnchor.constraint(equalTo: trailingAnchor, constant: 3),
            spinner.centerYAnchor.constraint(equalTo: centerYAnchor),

            button.leadingAnchor.constraint(equalTo: leadingAnchor),
            button.trailingAnchor.constraint(equalTo: trailingAnchor),
            button.topAnchor.constraint(equalTo: topAnchor),
            button.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (_: PlaylistDownloadBadgeView, _: UITraitCollection) in
            self?.updateIndicatorColors()
        }
    }

    private func updateIndicatorColors() {
        let color = usesDetailInk ? secondaryColor : .label
        trackLayer.strokeColor = color.withAlphaComponent(0.3).cgColor
        progressLayer.strokeColor = color.cgColor
        spinner.color = usesDetailInk ? color : nil
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if button.isUserInteractionEnabled {
            return bounds.inset(by: UIEdgeInsets(top: 0, left: -12, bottom: 0, right: 0)).contains(point)
        }
        return super.point(inside: point, with: event)
    }

    func configure(state: FrontAMDownloadState?, visible: Bool, onTap: (() -> Void)?) {
        tapHandler = onTap
        imageView.isHidden = true
        spinner.stopAnimating()
        spinner.isHidden = true
        ringView.isHidden = true
        button.isUserInteractionEnabled = false
        button.isAccessibilityElement = false
        button.accessibilityValue = nil
        isAccessibilityElement = false
        accessibilityLabel = nil

        guard visible, let state else {
            widthConstraint.constant = 0
            isHidden = true
            return
        }

        isHidden = false
        button.isAccessibilityElement = state != .downloaded
        switch state {
        case .downloaded:
            widthConstraint.constant = 14
            imageView.image = UIImage(systemName: "arrow.down.circle.fill",
                                      withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
            imageView.tintColor = secondaryColor
            imageView.isHidden = false
            isAccessibilityElement = true
            accessibilityLabel = pageText("已下载")
        case .failed:
            widthConstraint.constant = usesAccessibilityLayout ? 44 : 28
            imageView.image = UIImage(systemName: "exclamationmark.circle",
                                      withConfiguration: UIImage.SymbolConfiguration(pointSize: 14))
            imageView.tintColor = usesDetailInk ? secondaryColor : .label
            imageView.isHidden = false
            button.isUserInteractionEnabled = true
            button.accessibilityLabel = pageText("下载失败，轻点重试")
        case .queued, .waiting, .downloading:
            widthConstraint.constant = usesAccessibilityLayout ? 44 : 28
            let progress: CGFloat = if case .downloading(let value) = state { CGFloat(min(1, max(0, value))) } else { 0 }
            ringView.isHidden = false
            progressLayer.strokeEnd = progress
            button.isUserInteractionEnabled = true
            button.accessibilityLabel = state == .waiting ? pageText("等待 Wi-Fi，轻点停止下载") : pageText("停止下载")
            button.accessibilityValue = state.accessibilityStatus
        case .finishing:
            widthConstraint.constant = usesAccessibilityLayout ? 44 : 28
            spinner.isHidden = false
            spinner.startAnimating()
            spinner.accessibilityElementsHidden = true
            button.isUserInteractionEnabled = true
            button.accessibilityLabel = pageText("停止下载")
            button.accessibilityValue = state.accessibilityStatus
        }
    }
}

final class PlaylistAddMusicCell: UICollectionViewListCell {
    private var iconLeadingConstraint: NSLayoutConstraint?
    private var labelTrailingConstraint: NSLayoutConstraint?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        automaticallyUpdatesBackgroundConfiguration = false

        let iconBox = UIView()
        iconBox.backgroundColor = .tertiarySystemFill
        iconBox.layer.cornerRadius = 5
        iconBox.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(iconBox)

        let plusIcon = UIImageView(image: UIImage(systemName: "plus",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .medium)))
        plusIcon.tintColor = .label
        plusIcon.contentMode = .scaleAspectFit
        plusIcon.translatesAutoresizingMaskIntoConstraints = false
        iconBox.addSubview(plusIcon)

        let label = UILabel()
        label.text = pageText("添加音乐")
        label.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 16))
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.textColor = .label
        label.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(label)

        let horizontalMargin: CGFloat = traitCollection.horizontalSizeClass == .regular ? 28 : 20
        let iconLeading = iconBox.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: horizontalMargin)
        let labelTrailing = label.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -horizontalMargin)
        iconLeadingConstraint = iconLeading
        labelTrailingConstraint = labelTrailing

        NSLayoutConstraint.activate([
            iconLeading,
            iconBox.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 4),
            iconBox.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -4),
            iconBox.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            iconBox.widthAnchor.constraint(equalToConstant: 48),
            iconBox.heightAnchor.constraint(equalToConstant: 48),

            plusIcon.centerXAnchor.constraint(equalTo: iconBox.centerXAnchor),
            plusIcon.centerYAnchor.constraint(equalTo: iconBox.centerYAnchor),

            label.leadingAnchor.constraint(equalTo: iconBox.trailingAnchor, constant: 12),
            labelTrailing,
            label.centerYAnchor.constraint(equalTo: iconBox.centerYAnchor),
            label.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 4),
            label.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -4),
        ])

        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { [weak self] (_: PlaylistAddMusicCell, traits: UITraitCollection) in
            let margin: CGFloat = traits.horizontalSizeClass == .regular ? 28 : 20
            self?.iconLeadingConstraint?.constant = margin
            self?.labelTrailingConstraint?.constant = -margin
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var palette: CollectionPagePalette? {
        didSet { if oldValue != palette { setNeedsUpdateConfiguration() } }
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)
        backgroundConfiguration = CollectionTrackUI.translucentCellBackground(for: self, state: state, traitCollection: traitCollection, palette: palette)
    }
}

struct NativeAlbumRowContent: View {
    let song: LibrarySongItem
    let secondary: Color
    let icon: Color
    let play: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    var body: some View {
        HStack(spacing: 9) {
            AlbumSongPosition(song: song, foreground: secondary, favoriteColor: icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).font(.callout)
                    .foregroundStyle(song.unavailabilityReason == nil ? Color.primary : secondary)
                    .lineLimit(textSize.isAccessibilitySize ? nil : 1)
                if let reason = song.unavailabilityReason {
                    Text(reason).font(.footnote).foregroundStyle(secondary)
                        .lineLimit(textSize.isAccessibilitySize ? nil : 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAction { play() }
            .accessibilityValue(song.isFavorite ? pageText("已喜爱") : "")
            SongDownloadStatus(song: song, secondaryStyle: AnyShapeStyle(icon))
                .foregroundStyle(icon)
                .environment(\.detailDownloadInk, icon)
            if sizeClass == .regular, !textSize.isAccessibilitySize,
               let durationText = formattedTrackDuration(song.duration) {
                Text(durationText)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(secondary)
                    .padding(.leading, 8)
            }
        }
        .frame(minHeight: 52 + 1.0 / 3)
    }
}

public final class AlbumSelectionCell: UICollectionViewListCell {
    public let more = UIButton(type: .system)
    public var palette: CollectionPagePalette? {
        didSet { if oldValue != palette { setNeedsUpdateConfiguration() } }
    }
    public override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        automaticallyUpdatesBackgroundConfiguration = false
        more.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        more.setImage(UIImage(systemName: "ellipsis", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)), for: .normal)
        more.tintColor = .label
        more.showsMenuAsPrimaryAction = true
        more.accessibilityLabel = pageText("更多")
        accessories = [.customView(configuration: .init(customView: more, placement: .trailing(),
            reservedLayoutWidth: .custom(44), maintainsFixedSize: true))]
    }
    public required init?(coder: NSCoder) { fatalError() }

    public override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)
        backgroundConfiguration = CollectionTrackUI.translucentCellBackground(for: self, state: state, traitCollection: traitCollection, palette: palette)
    }
}
