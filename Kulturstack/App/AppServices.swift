import SwiftData

// Les services composés une fois sur le contexte de l'app et injectés aux écrans par initializer.
@MainActor
struct AppServices {
    let logRepository: any LogRepository
    let mediaRepository: any MediaRepository
    let logUseCase: LogUseCase
    let editUseCase: EditLogUseCase
    let logHistory: LogHistoryUseCase
    let enrichUseCase: EnrichUseCase
    let episodeUseCase: EpisodeUseCase
    let watchStatusUseCase: WatchStatusUseCase
    let inProgressUseCase: InProgressUseCase
    let refreshSeasonsUseCase: RefreshSeasonsUseCase
    let advanceUseCase: AdvanceUseCase
    let wipeUseCase: WipeUseCase
    let importUseCase: ImportUseCase
    let importHistoryUseCase: ImportHistoryUseCase
    let connectivity: any ConnectivityMonitoring

    init(context: ModelContext, detailsProviders: [any DetailsProvider] = [],
         episodeProviders: [any EpisodeProvider] = [],
         connectivity: any ConnectivityMonitoring = NetworkMonitor(),
         refreshHistory: any RefreshHistory = UserDefaultsRefreshHistory()) {
        let logRepository = SwiftDataLogRepository(context: context)
        let mediaRepository = SwiftDataMediaRepository(context: context)
        let dedup = DedupUseCase(repository: mediaRepository)
        self.logRepository = logRepository
        self.mediaRepository = mediaRepository
        logUseCase = LogUseCase(repository: mediaRepository, dedup: dedup)
        editUseCase = EditLogUseCase(repository: logRepository)
        logHistory = LogHistoryUseCase(dedup: dedup)
        enrichUseCase = EnrichUseCase(repository: mediaRepository, providers: detailsProviders)
        wipeUseCase = WipeUseCase(repository: mediaRepository)
        importUseCase = ImportUseCase(media: mediaRepository,
                                      episodes: SwiftDataEpisodeRepository(context: context))
        importHistoryUseCase = ImportHistoryUseCase(media: mediaRepository)
        episodeUseCase = EpisodeUseCase(repository: SwiftDataEpisodeRepository(context: context),
                                        providers: episodeProviders, log: logUseCase, edit: editUseCase)
        watchStatusUseCase = WatchStatusUseCase(log: logUseCase, edit: editUseCase)
        inProgressUseCase = InProgressUseCase(repository: logRepository)
        refreshSeasonsUseCase = RefreshSeasonsUseCase(media: mediaRepository, logs: logRepository,
                                                      episodes: episodeUseCase, history: refreshHistory)
        advanceUseCase = AdvanceUseCase(media: mediaRepository, episodes: episodeUseCase,
                                        status: watchStatusUseCase)
        self.connectivity = connectivity
    }
}
