(function () {
  const PACKS = {
    hans: {
      platform: 'Apple Vision Pro',
      posters: {
        player: {
          eyebrow: '为空间计算而生',
          title: ['本地音乐', '尽在眼前'],
          subtitle: '为 Apple Vision Pro 打造的干净播放器。打开文件即可播放，无需账号，没有广告与弹窗。',
          features: ['离线播放', '眼手操控', '本机资料库'],
        },
        library: {
          eyebrow: '井然有序的资料库',
          title: ['整个资料库', '一目了然'],
          subtitle: '按文件夹浏览音乐、有声书与播客，拖入文件即可导入，重复项也能轻松排查。',
          features: ['文件夹浏览', '拖放导入', '重复项检查'],
        },
        scenes: {
          eyebrow: '从容切换内容',
          title: ['音乐与有声书', '一键切换'],
          subtitle: '从工具栏选择场景，每种内容都有专属界面与控制方式，在窗口中从容切换。',
          features: ['音乐场景', '有声书场景', '专属控制'],
        },
        appearance: {
          eyebrow: '专注且私密',
          title: ['你的风格', '你的隐私'],
          subtitle: '四套精选主题随心切换。无需账号，资料库与播放记录只保存在这台设备上。',
          features: ['精选主题', '无需账号', '数据本机保存'],
        },
      },
      ui: {
        nowPlaying: '正在播放', library: '资料库', music: '音乐', audiobooks: '有声书',
        search: '搜索音频文件…', folders: ['音乐', '有声书', '播客'], counts: ['128 首歌曲', '24 本有声书', '56 个播客'],
        storage: '设备空间', storageUsed: '已用 3.2 GB / 共 32 GB', drop: '将音频文件拖入窗口即可导入',
        lookPinch: '注视并双指轻点，即可控制播放', chooseScene: '选择内容场景',
        sceneNote: '音乐与有声书拥有专属控制布局，切换场景不会打断当前播放。',
        musicDesc: '歌曲、专辑与播放列表', booksDesc: '章节、进度与播放速度', items: '128 首歌曲', books: '24 本有声书',
        appearance: '外观', appearanceDesc: '选择一套主题，改变整个窗口的氛围。', privacy: '隐私优先',
        privacyDesc: '资料库与播放记录只保存在本机，不上传服务器。', noAccount: '无需账号', onDevice: '仅存于设备',
      },
    },
    hant: {
      platform: 'Apple Vision Pro',
      posters: {
        player: {
          eyebrow: '為空間運算而生',
          title: ['本地音樂', '盡在眼前'],
          subtitle: '為 Apple Vision Pro 打造的乾淨播放器。打開檔案即可播放，無需帳號，沒有廣告與彈窗。',
          features: ['離線播放', '眼手操控', '本機資料庫'],
        },
        library: {
          eyebrow: '井然有序的資料庫',
          title: ['整個資料庫', '一目了然'],
          subtitle: '依資料夾瀏覽音樂、有聲書與播客，拖入檔案即可匯入，重複項目也能輕鬆排查。',
          features: ['資料夾瀏覽', '拖放匯入', '重複項目檢查'],
        },
        scenes: {
          eyebrow: '從容切換內容',
          title: ['音樂與有聲書', '一鍵切換'],
          subtitle: '從工具列選擇場景，每種內容都有專屬介面與控制方式，在視窗中從容切換。',
          features: ['音樂場景', '有聲書場景', '專屬控制'],
        },
        appearance: {
          eyebrow: '專注且私密',
          title: ['你的風格', '你的隱私'],
          subtitle: '四套精選主題随心切換。無需帳號，資料庫與播放記錄只保存在這台裝置上。',
          features: ['精選主題', '無需帳號', '資料僅存本機'],
        },
      },
      ui: {
        nowPlaying: '正在播放', library: '資料庫', music: '音樂', audiobooks: '有聲書',
        search: '搜尋音訊檔案…', folders: ['音樂', '有聲書', '播客'], counts: ['128 首歌曲', '24 本有聲書', '56 個播客'],
        storage: '裝置空間', storageUsed: '已用 3.2 GB / 共 32 GB', drop: '將音訊檔案拖入視窗即可匯入',
        lookPinch: '注視並雙指輕點，即可控制播放', chooseScene: '選擇內容場景',
        sceneNote: '音樂與有聲書擁有專屬控制佈局，切換場景不會中斷目前播放。',
        musicDesc: '歌曲、專輯與播放清單', booksDesc: '章節、進度與播放速度', items: '128 首歌曲', books: '24 本有聲書',
        appearance: '外觀', appearanceDesc: '選擇一套主題，改變整個視窗的氛圍。', privacy: '隱私優先',
        privacyDesc: '資料庫與播放記錄只保存在本機，不上傳伺服器。', noAccount: '無需帳號', onDevice: '僅存於裝置',
      },
    },
    ja: {
      platform: 'Apple Vision Pro',
      posters: {
        player: {
          eyebrow: '空間コンピューティングのために',
          title: ['ローカル音楽を', '目の前に'],
          subtitle: 'Apple Vision Pro のためのシンプルなプレーヤー。ファイルを開いてすぐ再生。アカウントも広告も不要です。',
          features: ['オフライン再生', '目と指で操作', '端末内ライブラリ'],
        },
        library: {
          eyebrow: '整理されたライブラリ',
          title: ['音楽も有声書籍も', 'すべて一か所に'],
          subtitle: 'フォルダごとに音楽、有声書籍、ポッドキャストを閲覧。ファイルのドラッグ＆ドロップや重複チェックにも対応。',
          features: ['フォルダ閲覧', 'ドラッグ＆ドロップ', '重複チェック'],
        },
        scenes: {
          eyebrow: '内容をすばやく切り替え',
          title: ['音楽と有声書籍を', 'ワンタップで切替'],
          subtitle: 'ツールバーからシーンを選択。コンテンツごとに最適な画面と操作が用意されています。',
          features: ['音楽シーン', '有声書籍シーン', '専用コントロール'],
        },
        appearance: {
          eyebrow: '集中でき、プライバシーも安心',
          title: ['自分のスタイル', '自分のプライバシー'],
          subtitle: '4つのテーマを自由に切り替え。アカウントは不要で、ライブラリと再生履歴はこの端末にのみ保存されます。',
          features: ['厳選テーマ', 'アカウント不要', '端末内に保存'],
        },
      },
      ui: {
        nowPlaying: '再生中', library: 'ライブラリ', music: '音楽', audiobooks: '有声書籍',
        search: 'オーディオファイルを検索…', folders: ['音楽', '有声書籍', 'ポッドキャスト'], counts: ['128 曲', '24 冊', '56 エピソード'],
        storage: '端末の容量', storageUsed: '32 GB 中 3.2 GB 使用', drop: '音声ファイルをウィンドウにドラッグして読み込み',
        lookPinch: '見つめて親指と人差し指をタップして再生操作', chooseScene: 'コンテンツを選択',
        sceneNote: '音楽と有声書籍には専用の操作レイアウトがあります。シーンの切り替えでも再生は続きます。',
        musicDesc: '曲、アルバム、プレイリスト', booksDesc: '章、進捗、再生速度', items: '128 曲', books: '24 冊',
        appearance: '外観', appearanceDesc: 'テーマを選んでウィンドウの雰囲気を変更できます。', privacy: 'プライバシー優先',
        privacyDesc: 'ライブラリと再生履歴は端末内にのみ保存され、サーバーには送信されません。', noAccount: 'アカウント不要', onDevice: '端末内のみ',
      },
    },
    en: {
      platform: 'Apple Vision Pro',
      posters: {
        player: {
          eyebrow: 'Built for spatial computing',
          title: ['Your local music,', 'beautifully in view'],
          subtitle: 'A clean player made for Apple Vision Pro. Open a file and press play — no account, no ads, no interruptions.',
          features: ['Offline playback', 'Eyes and hands', 'On-device library'],
        },
        library: {
          eyebrow: 'A library in perfect order',
          title: ['Every file,', 'right where it belongs'],
          subtitle: 'Browse music, audiobooks and podcasts by folder. Drag files into the window and keep duplicates in check.',
          features: ['Folder browsing', 'Drag and drop', 'Duplicate checks'],
        },
        scenes: {
          eyebrow: 'Switch without missing a beat',
          title: ['Music and audiobooks,', 'one tap apart'],
          subtitle: 'Choose a scene from the toolbar. Each format gets its own focused layout and familiar controls.',
          features: ['Music scene', 'Audiobook scene', 'Dedicated controls'],
        },
        appearance: {
          eyebrow: 'Focused and private',
          title: ['Your style.', 'Your privacy.'],
          subtitle: 'Pick from four curated themes. No account required, and your library and playback history stay on this device.',
          features: ['Curated themes', 'No account', 'Stays on device'],
        },
      },
      ui: {
        nowPlaying: 'Now Playing', library: 'Library', music: 'Music', audiobooks: 'Audiobooks',
        search: 'Search audio files…', folders: ['Music', 'Audiobooks', 'Podcasts'], counts: ['128 tracks', '24 books', '56 episodes'],
        storage: 'Device Storage', storageUsed: '3.2 GB of 32 GB used', drop: 'Drag audio files into the window to import',
        lookPinch: 'Look and pinch to control playback', chooseScene: 'Choose a content scene',
        sceneNote: 'Music and audiobooks have dedicated control layouts. Switching scenes keeps your playback going.',
        musicDesc: 'Songs, albums and playlists', booksDesc: 'Chapters, progress and speed', items: '128 tracks', books: '24 books',
        appearance: 'Appearance', appearanceDesc: 'Choose a theme to change the atmosphere of the entire window.', privacy: 'Privacy first',
        privacyDesc: 'Your library and playback history stay on this device. Nothing is uploaded.', noAccount: 'No account', onDevice: 'On device only',
      },
    },
    es: {
      platform: 'Apple Vision Pro',
      posters: {
        player: {
          eyebrow: 'Creado para la computación espacial',
          title: ['Tu música local,', 'siempre a la vista'],
          subtitle: 'Un reproductor limpio para Apple Vision Pro. Abre un archivo y dale a reproducir: sin cuenta, anuncios ni interrupciones.',
          features: ['Reproducción sin conexión', 'Ojos y manos', 'Biblioteca local'],
        },
        library: {
          eyebrow: 'Una biblioteca en perfecto orden',
          title: ['Cada archivo,', 'en su lugar'],
          subtitle: 'Explora música, audiolibros y pódcasts por carpeta. Arrastra archivos a la ventana y localiza duplicados fácilmente.',
          features: ['Explorador de carpetas', 'Arrastrar y soltar', 'Control de duplicados'],
        },
        scenes: {
          eyebrow: 'Cambia sin perder el ritmo',
          title: ['Música y audiolibros,', 'a un toque'],
          subtitle: 'Elige una escena desde la barra de herramientas. Cada formato tiene su propia interfaz y controles.',
          features: ['Escena de música', 'Escena de audiolibros', 'Controles específicos'],
        },
        appearance: {
          eyebrow: 'Concentración y privacidad',
          title: ['Tu estilo.', 'Tu privacidad.'],
          subtitle: 'Elige entre cuatro temas. No necesitas cuenta, y tu biblioteca e historial se guardan solo en este dispositivo.',
          features: ['Temas seleccionados', 'Sin cuenta', 'Solo en el dispositivo'],
        },
      },
      ui: {
        nowPlaying: 'Reproduciendo', library: 'Biblioteca', music: 'Música', audiobooks: 'Audiolibros',
        search: 'Buscar archivos de audio…', folders: ['Música', 'Audiolibros', 'Pódcasts'], counts: ['128 pistas', '24 libros', '56 episodios'],
        storage: 'Almacenamiento', storageUsed: '3,2 GB de 32 GB usados', drop: 'Arrastra archivos de audio a la ventana para importarlos',
        lookPinch: 'Mira y pellizca para controlar la reproducción', chooseScene: 'Elige una escena',
        sceneNote: 'Música y audiolibros tienen controles propios. Cambiar de escena no interrumpe la reproducción.',
        musicDesc: 'Canciones, álbumes y listas', booksDesc: 'Capítulos, progreso y velocidad', items: '128 pistas', books: '24 libros',
        appearance: 'Apariencia', appearanceDesc: 'Elige un tema para cambiar el ambiente de toda la ventana.', privacy: 'Privacidad primero',
        privacyDesc: 'Tu biblioteca e historial se guardan en este dispositivo. No se sube nada.', noAccount: 'Sin cuenta', onDevice: 'Solo en el dispositivo',
      },
    },
    de: {
      platform: 'Apple Vision Pro',
      posters: {
        player: {
          eyebrow: 'Für räumliches Computing entwickelt',
          title: ['Deine lokale Musik,', 'immer im Blick'],
          subtitle: 'Ein klarer Player für Apple Vision Pro. Datei öffnen und abspielen – ohne Konto, Werbung oder Unterbrechungen.',
          features: ['Offline-Wiedergabe', 'Augen und Hände', 'Lokale Mediathek'],
        },
        library: {
          eyebrow: 'Eine Mediathek in bester Ordnung',
          title: ['Jede Datei,', 'genau am richtigen Ort'],
          subtitle: 'Musik, Hörbücher und Podcasts nach Ordnern durchsuchen. Dateien ins Fenster ziehen und Duplikate prüfen.',
          features: ['Ordner durchsuchen', 'Drag & Drop', 'Duplikatprüfung'],
        },
        scenes: {
          eyebrow: 'Wechseln ohne Taktverlust',
          title: ['Musik und Hörbücher,', 'nur einen Tipp entfernt'],
          subtitle: 'Wähle eine Szene in der Symbolleiste. Jedes Format erhält ein eigenes Layout und vertraute Bedienelemente.',
          features: ['Musikszene', 'Hörbuchszene', 'Eigene Steuerung'],
        },
        appearance: {
          eyebrow: 'Fokussiert und privat',
          title: ['Dein Stil.', 'Deine Privatsphäre.'],
          subtitle: 'Wähle aus vier Themen. Kein Konto nötig – Mediathek und Wiedergabeverlauf bleiben auf diesem Gerät.',
          features: ['Kuratierte Themes', 'Ohne Konto', 'Bleibt auf dem Gerät'],
        },
      },
      ui: {
        nowPlaying: 'Wird wiedergegeben', library: 'Mediathek', music: 'Musik', audiobooks: 'Hörbücher',
        search: 'Audiodateien suchen…', folders: ['Musik', 'Hörbücher', 'Podcasts'], counts: ['128 Titel', '24 Bücher', '56 Folgen'],
        storage: 'Gerätespeicher', storageUsed: '3,2 GB von 32 GB belegt', drop: 'Audiodateien zum Importieren ins Fenster ziehen',
        lookPinch: 'Ansehen und mit zwei Fingern tippen', chooseScene: 'Inhaltsszene wählen',
        sceneNote: 'Musik und Hörbücher haben eigene Layouts. Beim Szenenwechsel läuft die Wiedergabe weiter.',
        musicDesc: 'Titel, Alben und Playlists', booksDesc: 'Kapitel, Fortschritt und Tempo', items: '128 Titel', books: '24 Bücher',
        appearance: 'Darstellung', appearanceDesc: 'Wähle ein Theme und verändere die Atmosphäre des gesamten Fensters.', privacy: 'Datenschutz zuerst',
        privacyDesc: 'Mediathek und Verlauf bleiben auf diesem Gerät. Nichts wird hochgeladen.', noAccount: 'Ohne Konto', onDevice: 'Nur auf dem Gerät',
      },
    },
    fr: {
      platform: 'Apple Vision Pro',
      posters: {
        player: {
          eyebrow: 'Pensé pour l’informatique spatiale',
          title: ['Votre musique locale,', 'toujours en vue'],
          subtitle: 'Un lecteur épuré pour Apple Vision Pro. Ouvrez un fichier et lancez la lecture, sans compte ni publicité.',
          features: ['Lecture hors ligne', 'Yeux et mains', 'Bibliothèque locale'],
        },
        library: {
          eyebrow: 'Une bibliothèque parfaitement organisée',
          title: ['Chaque fichier,', 'à sa place'],
          subtitle: 'Parcourez musique, livres audio et podcasts par dossier. Glissez vos fichiers dans la fenêtre et repérez les doublons.',
          features: ['Dossiers', 'Glisser-déposer', 'Doublons'],
        },
        scenes: {
          eyebrow: 'Changez sans perdre le rythme',
          title: ['Musique et livres audio,', 'à portée de doigt'],
          subtitle: 'Choisissez une scène dans la barre d’outils. Chaque format bénéficie de sa propre interface et de commandes adaptées.',
          features: ['Scène musicale', 'Scène livres audio', 'Commandes dédiées'],
        },
        appearance: {
          eyebrow: 'Concentration et confidentialité',
          title: ['Votre style.', 'Votre vie privée.'],
          subtitle: 'Choisissez parmi quatre thèmes. Sans compte, votre bibliothèque et votre historique restent sur cet appareil.',
          features: ['Thèmes soignés', 'Sans compte', 'Sur l’appareil'],
        },
      },
      ui: {
        nowPlaying: 'Lecture en cours', library: 'Bibliothèque', music: 'Musique', audiobooks: 'Livres audio',
        search: 'Rechercher des fichiers audio…', folders: ['Musique', 'Livres audio', 'Podcasts'], counts: ['128 morceaux', '24 livres', '56 épisodes'],
        storage: 'Stockage', storageUsed: '3,2 Go utilisés sur 32 Go', drop: 'Glissez des fichiers audio dans la fenêtre pour les importer',
        lookPinch: 'Regardez et pincez pour contrôler la lecture', chooseScene: 'Choisir une scène',
        sceneNote: 'Musique et livres audio ont leurs propres commandes. Changer de scène n’interrompt pas la lecture.',
        musicDesc: 'Morceaux, albums et playlists', booksDesc: 'Chapitres, progression et vitesse', items: '128 morceaux', books: '24 livres',
        appearance: 'Apparence', appearanceDesc: 'Choisissez un thème pour changer l’ambiance de la fenêtre.', privacy: 'Confidentialité d’abord',
        privacyDesc: 'Votre bibliothèque et votre historique restent sur cet appareil. Rien n’est envoyé.', noAccount: 'Sans compte', onDevice: 'Sur l’appareil',
      },
    },
    pt: {
      platform: 'Apple Vision Pro',
      posters: {
        player: {
          eyebrow: 'Feito para computação espacial',
          title: ['Sua música local,', 'sempre à vista'],
          subtitle: 'Um player limpo para Apple Vision Pro. Abra um arquivo e dê play — sem conta, anúncios ou interrupções.',
          features: ['Reprodução offline', 'Olhos e mãos', 'Biblioteca local'],
        },
        library: {
          eyebrow: 'Uma biblioteca em perfeita ordem',
          title: ['Cada arquivo,', 'no lugar certo'],
          subtitle: 'Navegue por músicas, audiolivros e podcasts em pastas. Arraste arquivos para a janela e verifique duplicatas.',
          features: ['Pastas', 'Arrastar e soltar', 'Verificar duplicatas'],
        },
        scenes: {
          eyebrow: 'Mude sem perder o ritmo',
          title: ['Música e audiolivros,', 'a um toque'],
          subtitle: 'Escolha uma cena na barra de ferramentas. Cada formato tem seu próprio layout e controles familiares.',
          features: ['Cena de música', 'Cena de audiolivros', 'Controles dedicados'],
        },
        appearance: {
          eyebrow: 'Foco e privacidade',
          title: ['Seu estilo.', 'Sua privacidade.'],
          subtitle: 'Escolha entre quatro temas. Não precisa de conta, e sua biblioteca e histórico ficam neste dispositivo.',
          features: ['Temas selecionados', 'Sem conta', 'No dispositivo'],
        },
      },
      ui: {
        nowPlaying: 'Reproduzindo', library: 'Biblioteca', music: 'Música', audiobooks: 'Audiolivros',
        search: 'Buscar arquivos de áudio…', folders: ['Música', 'Audiolivros', 'Podcasts'], counts: ['128 faixas', '24 livros', '56 episódios'],
        storage: 'Armazenamento', storageUsed: '3,2 GB de 32 GB usados', drop: 'Arraste arquivos de áudio para a janela para importar',
        lookPinch: 'Olhe e belisque para controlar a reprodução', chooseScene: 'Escolha uma cena',
        sceneNote: 'Música e audiolivros têm controles próprios. Trocar de cena não interrompe a reprodução.',
        musicDesc: 'Faixas, álbuns e playlists', booksDesc: 'Capítulos, progresso e velocidade', items: '128 faixas', books: '24 livros',
        appearance: 'Aparência', appearanceDesc: 'Escolha um tema para mudar o ambiente de toda a janela.', privacy: 'Privacidade em primeiro lugar',
        privacyDesc: 'Sua biblioteca e histórico ficam neste dispositivo. Nada é enviado.', noAccount: 'Sem conta', onDevice: 'Só no dispositivo',
      },
    },
    ko: {
      platform: 'Apple Vision Pro',
      posters: {
        player: {
          eyebrow: '공간 컴퓨팅을 위해 설계',
          title: ['내 기기의 음악을', '눈앞에서 감상하세요'],
          subtitle: 'Apple Vision Pro를 위한 깔끔한 플레이어입니다. 파일을 열고 재생하세요. 계정, 광고, 방해 없이 즐길 수 있습니다.',
          features: ['오프라인 재생', '눈과 손으로 조작', '기기 내 보관함'],
        },
        library: {
          eyebrow: '체계적으로 정리된 보관함',
          title: ['모든 파일을', '한눈에',
          ],
          subtitle: '폴더별로 음악, 오디오북, 팟캐스트를 탐색하세요. 파일을 창으로 끌어다 놓고 중복 항목도 확인할 수 있습니다.',
          features: ['폴더 탐색', '드래그 앤 드롭', '중복 확인'],
        },
        scenes: {
          eyebrow: '흐름을 끊지 않는 장면 전환',
          title: ['음악과 오디오북을', '한 번에 전환'],
          subtitle: '도구 모음에서 장면을 선택하세요. 각 콘텐츠에 맞는 화면과 익숙한 조작법을 제공합니다.',
          features: ['음악 장면', '오디오북 장면', '전용 컨트롤'],
        },
        appearance: {
          eyebrow: '집중과 개인정보 보호',
          title: ['나만의 스타일,', '나만의 프라이버시'],
          subtitle: '네 가지 테마를 자유롭게 선택하세요. 계정이 필요 없으며 보관함과 재생 기록은 이 기기에만 저장됩니다.',
          features: ['엄선된 테마', '계정 불필요', '기기에만 저장'],
        },
      },
      ui: {
        nowPlaying: '재생 중', library: '보관함', music: '음악', audiobooks: '오디오북',
        search: '오디오 파일 검색…', folders: ['음악', '오디오북', '팟캐스트'], counts: ['128곡', '24권', '56개 에피소드'],
        storage: '기기 저장 공간', storageUsed: '32GB 중 3.2GB 사용', drop: '오디오 파일을 창으로 끌어다 놓아 가져오기',
        lookPinch: '보고 두 손가락으로 가볍게 눌러 재생 제어', chooseScene: '콘텐츠 장면 선택',
        sceneNote: '음악과 오디오북은 각각의 조작 레이아웃을 사용합니다. 장면을 바꿔도 재생은 계속됩니다.',
        musicDesc: '노래, 앨범, 재생 목록', booksDesc: '챕터, 진행 상황, 재생 속도', items: '128곡', books: '24권',
        appearance: '모양', appearanceDesc: '테마를 선택해 전체 창의 분위기를 바꿔보세요.', privacy: '개인정보 보호 우선',
        privacyDesc: '보관함과 재생 기록은 이 기기에만 저장되며 서버로 전송되지 않습니다.', noAccount: '계정 불필요', onDevice: '기기에만 저장',
      },
    },
  };

  const ICONS = {
    music: '<path d="M9 18V5l12-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="18" cy="16" r="3"/>',
    book: '<path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/>',
    mic: '<rect x="9" y="2" width="6" height="12" rx="3"/><path d="M5 10v2a7 7 0 0 0 14 0v-2M12 19v3M8 22h8"/>',
    folder: '<path d="M3 7V5a2 2 0 0 1 2-2h5l2 3h7a2 2 0 0 1 2 2v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>',
    search: '<circle cx="11" cy="11" r="7"/><path d="m20 20-4-4"/>',
    plus: '<path d="M12 5v14M5 12h14"/>',
    chevron: '<path d="m9 18 6-6-6-6"/>',
    down: '<path d="m7 10 5 5 5-5"/>',
    gear: '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.9l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.9-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 0 1-4 0v-.1a1.7 1.7 0 0 0-1-1.5 1.7 1.7 0 0 0-1.9.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.9 1.7 1.7 0 0 0-1.5-1H3a2 2 0 0 1 0-4h.1a1.7 1.7 0 0 0 1.5-1 1.7 1.7 0 0 0-.3-1.9l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.9.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 0 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.9-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.9V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 0 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z"/>',
    shuffle: '<path d="M16 3h5v5M4 20 21 3M21 16v5h-5M15 15l6 6M4 4l5 5"/>',
    previous: '<path d="M19 20 9 12l10-8zM5 19V5"/>',
    play: '<path d="m8 5 11 7-11 7z"/>',
    pause: '<path d="M7 5h4v14H7zM14 5h4v14h-4z"/>',
    next: '<path d="m5 4 10 8-10 8zM19 5v14"/>',
    heart: '<path d="M20.8 4.6a5.5 5.5 0 0 0-7.8 0L12 5.7l-1.1-1.1a5.5 5.5 0 0 0-7.8 7.8l1.1 1.1L12 21l7.8-7.5 1.1-1.1a5.5 5.5 0 0 0-.1-7.8z"/>',
    eye: '<path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>',
    check: '<path d="m5 12 4 4L19 6"/>',
    download: '<path d="M12 3v12m-5-5 5 5 5-5M4 20h16"/>',
    shield: '<path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/><path d="m9 12 2 2 4-4"/>',
    sparkles: '<path d="m12 3 1.8 5.2L19 10l-5.2 1.8L12 17l-1.8-5.2L5 10l5.2-1.8zM19 16l.9 2.1L22 19l-2.1.9L19 22l-.9-2.1L16 19l2.1-.9z"/>',
    copy: '<rect x="8" y="8" width="12" height="12" rx="2"/><path d="M16 8V4H4v12h4"/>',
    device: '<rect x="5" y="2" width="14" height="20" rx="3"/><path d="M10 18h4"/>',
  };

  const icon = (name, className = '') =>
    `<svg class="${className}" viewBox="0 0 24 24" fill="none" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${ICONS[name] || ''}</svg>`;

  const params = new URLSearchParams(location.search);
  const lang = params.get('lang') || 'en';
  const pack = PACKS[lang] || PACKS.en;
  const poster = document.body.dataset.poster;
  const copy = pack.posters[poster] || pack.posters.player;
  const ui = pack.ui;

  document.documentElement.lang = ({ hans: 'zh-Hans', hant: 'zh-Hant', pt: 'pt-BR' })[lang] || lang;
  document.title = `Cisum — ${copy.title.join(' ')}`;

  document.getElementById('brand').innerHTML = `
    <img src="../assets/cisum-icon.png" alt="">
    <span class="brand-name">Cisum</span>
    <span class="platform-pill">${pack.platform}</span>`;

  document.getElementById('copy').innerHTML = `
    <div class="eyebrow">${copy.eyebrow}</div>
    <h1>${copy.title.join('<br>')}</h1>
    <p class="subtitle">${copy.subtitle}</p>
    <div class="feature-list">${copy.features.map((feature) => `<span class="feature">${icon('check')}${feature}</span>`).join('')}</div>`;

  document.getElementById('window').innerHTML = `
    <div class="window-toolbar">
      <div class="window-brand"><img src="../assets/cisum-icon.png" alt=""><span>Cisum</span></div>
      <div class="scene-pill">${icon('music')}<span>${ui.music}</span>${icon('down')}</div>
      <div class="toolbar-end">${icon('gear')}</div>
    </div>
    <div class="window-content">${renderWindow(poster, ui)}</div>`;

  function renderWindow(kind, p) {
    if (kind === 'library') return renderLibrary(p);
    if (kind === 'scenes') return renderScenes(p);
    if (kind === 'appearance') return renderAppearance(p);
    return renderPlayer(p);
  }

  function renderPlayer(p) {
    return `<div class="player-view">
      <div class="album-art">${icon('music')}</div>
      <div class="track-info"><div class="track-title">Midnight Reverie</div><div class="track-artist">Aurora Waves</div></div>
      <div class="progress"><div class="progress-track"><div class="progress-fill"></div><div class="progress-knob"></div></div><div class="progress-times"><span>1:47</span><span>4:12</span></div></div>
      <div class="controls">
        <div class="control-btn secondary">${icon('shuffle')}</div>
        <div class="control-btn secondary">${icon('previous')}</div>
        <div class="control-btn play">${icon('pause')}</div>
        <div class="control-btn secondary">${icon('next')}</div>
        <div class="control-btn secondary">${icon('heart')}</div>
      </div>
      <div class="interaction-hint">${icon('eye')}<span>${p.lookPinch}</span></div>
    </div>`;
  }

  function renderLibrary(p) {
    const icons = ['music', 'book', 'mic'];
    return `<div class="library-view">
      <div class="section-heading"><h2>${p.library}</h2><span class="add">${icon('plus')}</span></div>
      <div class="search">${icon('search')}<span>${p.search}</span></div>
      <div class="folder-list">${p.folders.map((name, index) => `
        <div class="folder-row">
          <div class="folder-icon ${index === 0 ? 'music' : index === 1 ? 'book' : 'podcast'}">${icon(icons[index])}</div>
          <div class="folder-meta"><div class="folder-name">${name}</div><div class="folder-count">${p.counts[index]}</div></div>
          <div class="folder-chevron">${icon('chevron')}</div>
        </div>`).join('')}
      </div>
      <div class="storage-card"><div class="storage-line"><span>${p.storage}</span><span>${p.storageUsed}</span></div><div class="storage-track"><div class="storage-fill"></div></div></div>
      <div class="drop-hint">${icon('download')}<span>${p.drop}</span></div>
    </div>`;
  }

  function renderScenes(p) {
    return `<div class="scenes-view">
      <div class="section-heading"><div><h2>${p.chooseScene}</h2><p>${p.sceneNote}</p></div></div>
      <div class="scene-grid">
        <div class="scene-card selected">
          <div class="scene-card-icon">${icon('music')}</div><h3>${p.music}</h3><p>${p.musicDesc}</p>
          <div class="scene-card-footer"><span>${p.items}</span><span class="selected-mark">${icon('check')}</span></div>
        </div>
        <div class="scene-card books">
          <div class="scene-card-icon">${icon('book')}</div><h3>${p.audiobooks}</h3><p>${p.booksDesc}</p>
          <div class="scene-card-footer"><span>${p.books}</span></div>
        </div>
      </div>
      <div class="scene-note">${icon('sparkles')}<span>${p.sceneNote}</span></div>
    </div>`;
  }

  function renderAppearance(p) {
    return `<div class="appearance-view">
      <div class="section-heading"><div><h2>${p.appearance}</h2><p>${p.appearanceDesc}</p></div></div>
      <div class="theme-grid">
        ${[['Lumi', 'lumi'], ['Midnight', 'midnight'], ['River', 'river'], ['Autumn', 'autumn']].map(([name, id], index) => `
          <div class="theme-card ${index === 0 ? 'active' : ''}">
            <div class="theme-preview theme-${id}"><div class="mini-art"></div><div class="mini-lines"><i></i><i></i></div></div>
            <div class="theme-name"><span>${name}</span>${index === 0 ? icon('check') : ''}</div>
          </div>`).join('')}
      </div>
      <div class="privacy-card">
        <div class="privacy-title">${icon('shield')}<span>${p.privacy}</span></div>
        <p>${p.privacyDesc}</p>
        <div class="privacy-tags"><span>${p.noAccount}</span><span>${p.onDevice}</span></div>
      </div>
    </div>`;
  }
})();
