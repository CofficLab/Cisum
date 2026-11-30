/* Cisum marketing mockup builder — injects an iPhone screen into #phone.
   Shared by every poster language; UI chrome strings live in PACKS. */

(function () {
  const PACKS = {
    hans: {
      nowPlaying: '正在播放',
      tabs: ['资料库', '播放', '设置'],
      search: '搜索音频文件…',
      crumb: ['首页', '所有位置'],
      storageName: '我的 iPhone',
      used: (u, t) => `已用 ${u} GB / 共 ${t} GB`,
      units: {
        tracks: (n, s) => `${n} 首歌曲 · ${s}`,
        books: (n, s) => `${n} 本有声书 · ${s}`,
        episodes: (n, s) => `${n} 个播客 · ${s}`,
        files: (n, s) => `${n} 个文件 · ${s}`,
      },
      folders: ['音乐', '有声书', '播客', '下载', '导入'],
      add: '添加位置',
      theme: '午夜',
      widgetDate: '1月15日 星期三',
      widgetTime: '上午 9:41',
      searchShort: '搜索',
      weatherCity: '上海',
      weatherDesc: '多云',
      activity: '活动',
      widgetLabel: 'CISUM · 正在播放',
    },
    hant: {
      nowPlaying: '正在播放',
      tabs: ['資料庫', '播放', '設定'],
      search: '搜尋音訊檔案…',
      crumb: ['首頁', '所有位置'],
      storageName: '我的 iPhone',
      used: (u, t) => `已用 ${u} GB / 共 ${t} GB`,
      units: {
        tracks: (n, s) => `${n} 首歌曲 · ${s}`,
        books: (n, s) => `${n} 本有聲書 · ${s}`,
        episodes: (n, s) => `${n} 個播客 · ${s}`,
        files: (n, s) => `${n} 個檔案 · ${s}`,
      },
      folders: ['音樂', '有聲書', '播客', '下載', '匯入'],
      add: '加入位置',
      theme: '午夜',
      widgetDate: '1月15日 週三',
      widgetTime: '上午 9:41',
      searchShort: '搜尋',
      weatherCity: '上海',
      weatherDesc: '多雲',
      activity: '活動',
      widgetLabel: 'CISUM · 正在播放',
    },
    ja: {
      nowPlaying: '再生中',
      tabs: ['ライブラリ', '再生', '設定'],
      search: 'オーディオファイルを検索…',
      crumb: ['ホーム', 'すべての場所'],
      storageName: '私のiPhone',
      used: (u, t) => `${t} GB中 ${u} GBを使用`,
      units: {
        tracks: (n, s) => `${n} 曲 · ${s}`,
        books: (n, s) => `${n} 冊 · ${s}`,
        episodes: (n, s) => `${n} エピソード · ${s}`,
        files: (n, s) => `${n} 件のファイル · ${s}`,
      },
      folders: ['ミュージック', 'オーディオブック', 'ポッドキャスト', 'ダウンロード', '読み込み'],
      add: '場所を追加',
      theme: 'ミッドナイト',
      widgetDate: '1月15日 (水)',
      widgetTime: '午前 9:41',
      searchShort: '検索',
      weatherCity: '上海',
      weatherDesc: 'おおむね曇り',
      activity: 'アクティビティ',
      widgetLabel: 'CISUM · 再生中',
    },
    en: {
      nowPlaying: 'Now Playing',
      tabs: ['Library', 'Playing', 'Settings'],
      search: 'Search audio files…',
      crumb: ['Home', 'All Locations'],
      storageName: 'On My iPhone',
      used: (u, t) => `${u} GB of ${t} GB used`,
      units: {
        tracks: (n, s) => `${n} tracks · ${s}`,
        books: (n, s) => `${n} books · ${s}`,
        episodes: (n, s) => `${n} episodes · ${s}`,
        files: (n, s) => `${n} files · ${s}`,
      },
      folders: ['Music', 'Audiobooks', 'Podcasts', 'Downloads', 'Imported'],
      add: 'Add Location',
      theme: 'Midnight',
      widgetDate: 'Wednesday, Jan 15',
      widgetTime: '9:41 AM',
      searchShort: 'Search',
      weatherCity: 'Shanghai',
      weatherDesc: 'Mostly Cloudy',
      activity: 'Activity',
      widgetLabel: 'CISUM · NOW PLAYING',
    },
    es: {
      nowPlaying: 'Reproduciendo',
      tabs: ['Biblioteca', 'Reproducción', 'Ajustes'],
      search: 'Buscar archivos de audio…',
      crumb: ['Inicio', 'Todas las ubicaciones'],
      storageName: 'En mi iPhone',
      used: (u, t) => `${u} GB de ${t} GB usados`,
      units: {
        tracks: (n, s) => `${n} pistas · ${s}`,
        books: (n, s) => `${n} libros · ${s}`,
        episodes: (n, s) => `${n} episodios · ${s}`,
        files: (n, s) => `${n} archivos · ${s}`,
      },
      folders: ['Música', 'Audiolibros', 'Podcasts', 'Descargas', 'Importados'],
      add: 'Añadir ubicación',
      theme: 'Medianoche',
      widgetDate: 'mié, 15 de ene',
      widgetTime: '9:41',
      searchShort: 'Buscar',
      weatherCity: 'Shanghái',
      weatherDesc: 'Parcialmente nublado',
      activity: 'Actividad',
      widgetLabel: 'CISUM · REPRODUCIENDO',
    },
    de: {
      nowPlaying: 'Wird wiedergegeben',
      tabs: ['Mediathek', 'Wiedergabe', 'Einstellungen'],
      search: 'Audiodateien suchen…',
      crumb: ['Start', 'Alle Orte'],
      storageName: 'Auf meinem iPhone',
      used: (u, t) => `${u} GB von ${t} GB belegt`,
      units: {
        tracks: (n, s) => `${n} Titel · ${s}`,
        books: (n, s) => `${n} Bücher · ${s}`,
        episodes: (n, s) => `${n} Folgen · ${s}`,
        files: (n, s) => `${n} Dateien · ${s}`,
      },
      folders: ['Musik', 'Hörbücher', 'Podcasts', 'Downloads', 'Importiert'],
      add: 'Ort hinzufügen',
      theme: 'Mitternacht',
      widgetDate: 'Mittwoch, 15. Jan.',
      widgetTime: '9:41',
      searchShort: 'Suchen',
      weatherCity: 'Shanghai',
      weatherDesc: 'Überwiegend bewölkt',
      activity: 'Aktivität',
      widgetLabel: 'CISUM · WIEDERGABE',
    },
    fr: {
      nowPlaying: 'Lecture en cours',
      tabs: ['Bibliothèque', 'Lecture', 'Réglages'],
      search: 'Rechercher des fichiers audio…',
      crumb: ['Accueil', 'Tous les emplacements'],
      storageName: 'Sur mon iPhone',
      used: (u, t) => `${u} Go utilisés sur ${t} Go`,
      units: {
        tracks: (n, s) => `${n} morceaux · ${s}`,
        books: (n, s) => `${n} livres · ${s}`,
        episodes: (n, s) => `${n} épisodes · ${s}`,
        files: (n, s) => `${n} fichiers · ${s}`,
      },
      folders: ['Musique', 'Livres audio', 'Podcasts', 'Téléchargements', 'Importés'],
      add: 'Ajouter un emplacement',
      theme: 'Minuit',
      widgetDate: 'mer. 15 janv.',
      widgetTime: '9:41',
      searchShort: 'Rechercher',
      weatherCity: 'Shanghai',
      weatherDesc: 'Plutôt nuageux',
      activity: 'Activité',
      widgetLabel: 'CISUM · LECTURE',
    },
    pt: {
      nowPlaying: 'Reproduzindo',
      tabs: ['Biblioteca', 'Reprodução', 'Ajustes'],
      search: 'Buscar arquivos de áudio…',
      crumb: ['Início', 'Todos os locais'],
      storageName: 'No Meu iPhone',
      used: (u, t) => `${u} GB de ${t} GB usados`,
      units: {
        tracks: (n, s) => `${n} faixas · ${s}`,
        books: (n, s) => `${n} livros · ${s}`,
        episodes: (n, s) => `${n} episódios · ${s}`,
        files: (n, s) => `${n} arquivos · ${s}`,
      },
      folders: ['Música', 'Audiolivros', 'Podcasts', 'Downloads', 'Importados'],
      add: 'Adicionar local',
      theme: 'Meia-noite',
      widgetDate: 'qua, 15 de jan',
      widgetTime: '9:41',
      searchShort: 'Buscar',
      weatherCity: 'Xangai',
      weatherDesc: 'Parcialmente nublado',
      activity: 'Atividade',
      widgetLabel: 'CISUM · REPRODUZINDO',
    },
    ko: {
      nowPlaying: '재생 중',
      tabs: ['보관함', '재생', '설정'],
      search: '오디오 파일 검색…',
      crumb: ['홈', '모든 위치'],
      storageName: '나의 iPhone',
      used: (u, t) => `${t} GB 중 ${u} GB 사용`,
      units: {
        tracks: (n, s) => `${n}곡 · ${s}`,
        books: (n, s) => `${n}권 · ${s}`,
        episodes: (n, s) => `${n}개 에피소드 · ${s}`,
        files: (n, s) => `${n}개 파일 · ${s}`,
      },
      folders: ['음악', '오디오북', '팟캐스트', '다운로드', '가져온 항목'],
      add: '위치 추가',
      theme: '미드나잇',
      widgetDate: '1월 15일 수요일',
      widgetTime: '오전 9:41',
      searchShort: '검색',
      weatherCity: '상하이',
      weatherDesc: '대체로 흐림',
      activity: '활동',
      widgetLabel: 'CISUM · 재생 중',
    },
  };

  const SVG_MUSIC =
    '<svg viewBox="0 0 24 24"><path d="M9 18V5l12-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="18" cy="16" r="3"/></svg>';
  const SVG_STATUS =
    '<div class="icons"><svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round"><path d="M5 12.55a11 11 0 0 1 14.08 0"/><path d="M8.53 16.11a6 6 0 0 1 6.95 0"/><path d="M12 20h.01"/></svg><svg viewBox="0 0 24 24"><rect x="1" y="6" width="18" height="12" rx="2" stroke="#fff" stroke-width="2" fill="none"/><line x1="23" y1="10" x2="23" y2="14" stroke="#fff" stroke-width="2"/></svg></div>';
  const SVG_CHEV =
    '<svg viewBox="0 0 24 24"><polyline points="9 18 15 12 9 6"/></svg>';
  const SVG_FOLDER_TAB =
    '<svg viewBox="0 0 24 24"><path d="M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5l2 3h9a2 2 0 0 1 2 2z"/></svg>';
  const SVG_BOOK =
    '<svg viewBox="0 0 24 24"><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/></svg>';
  const SVG_GEAR =
    '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>';
  const SVG_SEARCH =
    '<svg viewBox="0 0 24 24"><circle cx="11" cy="11" r="8"/><line x1="21" y1="21" x2="16.65" y2="16.65"/></svg>';
  const SVG_PLUS =
    '<svg viewBox="0 0 24 24"><line x1="12" y1="5" x2="12" y2="19"/><line x1="5" y1="12" x2="19" y2="12"/></svg>';

  const tabBar = (p, active) =>
    `<div class="tab-bar">
      <div class="tab-item ${active === 0 ? 'active' : ''}">${SVG_FOLDER_TAB}<span class="label">${p.tabs[0]}</span></div>
      <div class="tab-item ${active === 1 ? 'active' : ''}">${SVG_MUSIC}<span class="label">${p.tabs[1]}</span></div>
      <div class="tab-item ${active === 2 ? 'active' : ''}">${SVG_GEAR}<span class="label">${p.tabs[2]}</span></div>
    </div>`;

  const playerBody = (p) => `
    <div class="now-playing">
      <div class="np-nav">
        ${SVG_CHEV}
        <span class="title">${p.nowPlaying}</span>
        <svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="1"/><circle cx="19" cy="12" r="1"/><circle cx="5" cy="12" r="1"/></svg>
      </div>
      <div class="album-art">${SVG_MUSIC}</div>
      <div class="track-info">
        <div class="track-title">Midnight Reverie</div>
        <div class="track-artist">Aurora Waves</div>
      </div>
      <div class="progress-section">
        <div class="progress-bar-wrap">
          <div class="progress-bar-fill"></div>
          <div class="progress-thumb"></div>
        </div>
        <div class="progress-times"><span>1:47</span><span>4:12</span></div>
      </div>
      <div class="controls">
        <div class="ctrl-btn secondary"><svg viewBox="0 0 24 24"><polyline points="17 1 21 5 17 9"/><path d="M3 11V9a4 4 0 0 1 4-4h14"/><polyline points="7 23 3 19 7 15"/><path d="M21 13v2a4 4 0 0 1-4 4H3"/></svg></div>
        <div class="ctrl-btn secondary"><svg viewBox="0 0 24 24"><polygon points="19 20 9 12 19 4 19 20"/><line x1="5" y1="19" x2="5" y2="5"/></svg></div>
        <div class="play-btn"><svg viewBox="0 0 24 24"><rect x="6" y="4" width="4" height="16"/><rect x="14" y="4" width="4" height="16"/></svg></div>
        <div class="ctrl-btn secondary"><svg viewBox="0 0 24 24"><polygon points="5 4 15 12 5 20 5 4"/><line x1="19" y1="5" x2="19" y2="19"/></svg></div>
        <div class="ctrl-btn secondary"><svg viewBox="0 0 24 24"><path d="M20.84 4.61a5.5 5.5 0 0 0-7.78 0L12 5.67l-1.06-1.06a5.5 5.5 0 0 0-7.78 7.78l1.06 1.06L12 21.23l7.78-7.78 1.06-1.06a5.5 5.5 0 0 0 0-7.78z"/></svg></div>
      </div>
      <div class="bottom-actions">
        <svg viewBox="0 0 24 24"><path d="M20.59 13.41l-7.17 7.17a2 2 0 0 1-2.83 0L2 12V2h10l8.59 8.59a2 2 0 0 1 0 2.82z"/><line x1="7" y1="7" x2="7.01" y2="7"/></svg>
        <svg viewBox="0 0 24 24"><rect x="3" y="3" width="7" height="7"/><rect x="14" y="3" width="7" height="7"/><rect x="14" y="14" width="7" height="7"/><rect x="3" y="14" width="7" height="7"/></svg>
        <svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="10"/><polyline points="12 6 12 12 16 14"/></svg>
        <svg viewBox="0 0 24 24"><path d="M4 12v8a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-8"/><polyline points="16 6 12 2 8 6"/><line x1="12" y1="2" x2="12" y2="15"/></svg>
      </div>
    </div>`;

  const libraryBody = (p) => {
    const kinds = [
      { cls: 'audio', icon: SVG_MUSIC, unit: 'tracks', n: 128, size: '2.1 GB' },
      { cls: 'book', icon: SVG_BOOK, unit: 'books', n: 24, size: '860 MB' },
      { cls: 'video', icon: '<svg viewBox="0 0 24 24"><path d="M12 1a3 3 0 0 0-3 3v8a3 3 0 0 0 6 0V4a3 3 0 0 0-3-3z"/><path d="M19 10v2a7 7 0 0 1-14 0v-2"/><line x1="12" y1="19" x2="12" y2="23"/><line x1="8" y1="23" x2="16" y2="23"/></svg>', unit: 'episodes', n: 56, size: '420 MB' },
      { cls: 'download', icon: '<svg viewBox="0 0 24 24"><path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="7 10 12 15 17 10"/><line x1="12" y1="15" x2="12" y2="3"/></svg>', unit: 'files', n: 8, size: '160 MB' },
      { cls: 'import-icon', icon: '<svg viewBox="0 0 24 24"><path d="M4 12v8a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-8"/><polyline points="16 6 12 2 8 6"/><line x1="12" y1="2" x2="12" y2="15"/></svg>', unit: 'files', n: 15, size: '94 MB' },
    ];
    const rows = kinds
      .map(
        (k, i) => `
      <div class="folder-item">
        <div class="folder-icon ${k.cls}">${k.icon}</div>
        <div class="folder-meta">
          <span class="folder-name">${p.folders[i]}</span>
          <span class="folder-count">${p.units[k.unit](k.n, k.size)}</span>
        </div>
        <div class="folder-chevron">${SVG_CHEV}</div>
      </div>`
      )
      .join('');
    return `
      <div class="lib-header"><span class="title">${p.tabs[0]}</span>${SVG_PLUS}</div>
      <div class="search-bar">${SVG_SEARCH}${p.search}</div>
      <div class="folder-path"><span>${p.crumb[0]}</span><span>›</span><span class="current">${p.crumb[1]}</span></div>
      <div class="storage-bar">
        <div class="storage-label">
          <span class="name">${p.storageName}</span>
          <span class="size">${p.used('3.2', '32')}</span>
        </div>
        <div class="storage-track"><div class="storage-fill"></div></div>
      </div>
      <div class="folder-list">${rows}</div>
      <div class="add-folder-btn">${SVG_PLUS}${p.add}</div>
      ${tabBar(p, 0)}`;
  };

  const themeBody = (p) => `
    <div class="theme-header"><span class="title">${p.nowPlaying}</span></div>
    <div class="theme-album">${SVG_MUSIC}</div>
    <div class="theme-track-info">
      <div class="theme-track-title">Midnight Reverie</div>
      <div class="theme-track-artist">Aurora Waves</div>
    </div>
    <div class="theme-progress"><div class="theme-progress-bar"><div class="theme-progress-fill"></div></div></div>
    <div class="theme-controls">
      <svg class="secondary" width="22" height="22" viewBox="0 0 24 24"><polygon points="19 20 9 12 19 4 19 20"/><line x1="5" y1="19" x2="5" y2="5"/></svg>
      <div class="theme-play-btn"><svg width="24" height="24" viewBox="0 0 24 24"><rect x="6" y="4" width="4" height="16"/><rect x="14" y="4" width="4" height="16"/></svg></div>
      <svg class="secondary" width="22" height="22" viewBox="0 0 24 24"><polygon points="5 4 15 12 5 20 5 4"/><line x1="19" y1="5" x2="19" y2="19"/></svg>
    </div>
    <div class="theme-pick">
      <div class="tp-label">${p.theme}</div>
      <div class="tp-row">
        <span class="tp tp-midnight"></span>
        <span class="tp tp-ocean"></span>
        <span class="tp tp-sunset"></span>
        <span class="tp tp-forest"></span>
      </div>
    </div>`;

  const widgetBody = (p) => `
    <div class="widget-grid">
      <div class="widget-date">${p.widgetDate}<span>${p.widgetTime}</span></div>
      <div class="search-bar-widget">${SVG_SEARCH}${p.searchShort}</div>
      <div class="widget-box weather widget-small">
        <div class="w-city">${p.weatherCity}</div>
        <div class="w-temp">8°</div>
        <div class="w-desc">${p.weatherDesc}</div>
      </div>
      <div class="widget-box activity widget-small">
        <div class="aw-title">${p.activity}</div>
        <div class="aw-rings"><div class="aw-ring red"></div><div class="aw-ring green"></div></div>
      </div>
      <div class="widget-box cisum widget-large">
        <div class="cw-header">
          <div class="cw-icon">${SVG_MUSIC}</div>
          <span class="cw-label">${p.widgetLabel}</span>
        </div>
        <div class="cw-track">Midnight Reverie</div>
        <div class="cw-artist">Aurora Waves</div>
        <div class="cw-progress"><div class="cw-progress-fill"></div></div>
        <div class="cw-controls">
          <svg viewBox="0 0 24 24"><polygon points="19 20 9 12 19 4 19 20"/><line x1="5" y1="19" x2="5" y2="5"/></svg>
          <div class="cw-play"><svg viewBox="0 0 24 24"><polygon points="5 3 19 12 5 21 5 3"/></svg></div>
          <svg viewBox="0 0 24 24"><polygon points="5 4 15 12 5 20 5 4"/><line x1="19" y1="5" x2="19" y2="19"/></svg>
        </div>
      </div>
      <div class="widget-box photos widget-large"><div class="photo"></div><div class="photo"></div><div class="photo"></div></div>
    </div>`;

  const SVG_DOCK_GLOBE =
    '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="10"/><line x1="2" y1="12" x2="22" y2="12"/><path d="M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10z"/></svg>';
  const SVG_DOCK_PHONE =
    '<svg viewBox="0 0 24 24"><path d="M22 16.92v3a2 2 0 0 1-2.18 2 19.79 19.79 0 0 1-8.63-3.07 19.5 19.5 0 0 1-6-6 19.79 19.79 0 0 1-3.07-8.67A2 2 0 0 1 4.11 2h3a2 2 0 0 1 2 1.72 12.84 12.84 0 0 0 .7 2.81 2 2 0 0 1-.45 2.11L8.09 9.91a16 16 0 0 0 6 6l1.27-1.27a2 2 0 0 1 2.11-.45 12.84 12.84 0 0 0 2.81.7A2 2 0 0 1 22 16.92z"/></svg>';
  const SVG_DOCK_CAMERA =
    '<svg viewBox="0 0 24 24"><path d="M23 19a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h4l2-3h6l2 3h4a2 2 0 0 1 2 2z"/><circle cx="12" cy="13" r="4"/></svg>';
  const SVG_DOCK_MUSIC =
    '<svg viewBox="0 0 24 24"><path d="M9 18V5l12-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="18" cy="16" r="3"/></svg>';

  const dock = () => `
    <div class="dock">
      <span class="d-green">${SVG_DOCK_PHONE}</span>
      <span class="d-blue">${SVG_DOCK_GLOBE}</span>
      <span class="d-gray">${SVG_DOCK_CAMERA}</span>
      <span class="d-purple">${SVG_DOCK_MUSIC}</span>
    </div>`;

  window.renderCisum = function (cfg) {
    const p = PACKS[cfg.lang] || PACKS.en;
    let body = playerBody(p);
    if (cfg.view === 'library') body = libraryBody(p);
    else if (cfg.view === 'theme') body = themeBody(p);
    else if (cfg.view === 'widget') body = widgetBody(p) + dock();
    document.getElementById('phone').className =
      'phone-frame' + (cfg.view === 'theme' ? ' theme-midnight' : '');
    document.getElementById('phone').innerHTML =
      `<div class="phone-notch"></div>
      <div class="phone-status"><span class="time">9:41</span>${SVG_STATUS}</div>
      ${body}
      <div class="home-indicator"><span></span></div>`;
  };
})();
