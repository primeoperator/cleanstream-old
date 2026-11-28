# CleanStream MVP — локальный стенд и серверный media pipeline

Комплект содержит:

- `web/player/` — адаптивный WebRTC/WHEP-плеер без фреймворков;
- `web/publisher/` — браузерный WHIP-публикатор для OBS Virtual Camera + виртуального аудиоустройства;
- `web/overlay/` — прозрачный OBS Browser Source с автоматической ротацией рекламных карточек;
- `mediamtx/mediamtx.yml` — конфигурация локального MediaMTX;
- `scripts/run-twitch-overlay.sh` — серверная рекламная ветка FFmpeg с ротацией трёх PNG-креативов;
- `scripts/run-clean-webrtc-audio-bridge.sh` — необязательный мост AAC → Opus для RTMP/SRT-источников;
- `start-cleanstream.bat` + `scripts/start-obs-outputs.ps1` — запуск локальной инфраструктуры и управление OBS через obs-websocket.

## 0. Требования

Для локального стенда:

- Windows 10/11;
- OBS Studio x64;
- Docker Desktop с Docker Compose;
- Chrome или Edge;
- VB-Audio Cable (если нужно передать звук OBS в браузерный WHIP-публикатор).

Docker-порты привязаны к `127.0.0.1`, а не ко всем сетевым интерфейсам. Это намеренно: конфигурация предназначена для локального теста и не должна выставляться в интернет без аутентификации, TLS и правильной ICE-конфигурации.

## 1. Запуск локального стенда

1. Установите Docker Desktop и запустите его.
2. Распакуйте папку проекта.
3. Запустите `start-cleanstream.bat`.
4. Откроются OBS, страница публикатора и страница плеера.
5. В OBS создайте сцены, описанные ниже.
6. В браузере публикатора выберите `OBS Virtual Camera` и `CABLE Output` (если используете VB-CABLE), затем нажмите **Запустить clean uplink**.
7. В плеере нажмите **Подключиться**. Для локального стенда WHEP endpoint уже задан: `http://127.0.0.1:8889/clean/whep`.

### Автоматизация OBS после первоначальной настройки

В OBS откройте `Tools → WebSocket Server Settings`, включите WebSocket server, оставьте порт `4455` и установите пароль. WebSocket встроен в OBS Studio 28.0.0 и новее. Перед первым запуском вручную закрепите Virtual Camera за сценой `Clean_Source` через меню шестерёнки.

После этого `start-cleanstream.bat` вызывает `scripts/start-obs-outputs.ps1`. Скрипт проходит OBS WebSocket 5.x handshake, запрашивает пароль безопасным вводом, переводит Program на `Twitch_Output`, запускает Virtual Camera и основной OBS stream, если они ещё не запущены. Он не меняет stream key и не сохраняет пароль. В браузере остаётся одно обязательное действие — разрешить доступ к камере/аудио и нажать **Запустить clean uplink**; браузерное разрешение невозможно безопасно обходить автоматизацией.

Можно запустить инфраструктуру вручную из корня проекта:

```bash
docker compose up -d
docker compose ps
docker compose logs -f mediamtx
```

Остановка:

```bash
docker compose down
```

Локальные страницы:

- Publisher: `http://127.0.0.1:8080/publisher/`
- Player: `http://127.0.0.1:8080/player/`
- Overlay для OBS: `http://127.0.0.1:8080/overlay/`
- WHIP ingest: `http://127.0.0.1:8889/clean/whip`
- SRT ingest listener: `127.0.0.1:8890/udp`
- WHEP playback: `http://127.0.0.1:8889/clean/whep`
- RTSP локальный просмотр/вход для FFmpeg: `rtsp://127.0.0.1:8554/clean`

## 2. OBS: две сцены и независимый clean output

### Сцена `Clean_Source`

Создайте сцену `Clean_Source`. Добавьте в неё только:

- Game Capture / Display Capture;
- камеру;
- микрофон;
- игровые и системные источники звука, которые должны слышать платные зрители.

Не добавляйте сюда браузерный рекламный оверлей, донаты и другие элементы, которые должны отсутствовать в платной версии.

### Сцена `Twitch_Output`

Создайте сцену `Twitch_Output` и добавьте:

1. `Scene` source → выберите `Clean_Source`;
2. `Browser Source` → URL `http://127.0.0.1:8080/overlay/`;
3. размеры Browser Source: 1920 × 1080;
4. включите отображение источника поверх вложенной сцены;
5. отключите `Shutdown source when not visible`, чтобы таймер ротации не сбрасывался при переключении.

В качестве Program-сцены OBS используйте `Twitch_Output`. Основной RTMP-выход OBS направляется в Twitch.

### Закрепление чистой сцены в OBS Virtual Camera

В OBS откройте меню шестерёнки рядом с **Start Virtual Camera** и выберите режим `Scene`, затем укажите `Clean_Source`. В этом режиме виртуальная камера показывает фиксированную сцену, даже когда основной Program — `Twitch_Output`.

Запустите Virtual Camera. В браузерном публикаторе выберите её как видеоустройство.

### Звук через VB-CABLE (Windows)

1. Установите VB-Audio Cable.
2. В OBS → Settings → Audio → Advanced установите Monitoring Device = `CABLE Input`.
3. В Advanced Audio Properties для микрофона и нужных аудиоисточников выберите `Monitor and Output`.
4. В браузерном публикаторе выберите аудиоустройство записи `CABLE Output`.
5. Проверьте отсутствие эха и двойного звука в наушниках.

Если мониторинг OBS уже используется для других задач, заведите отдельную виртуальную аудиошину и не направляйте в неё звук браузерного плеера, иначе появится аудиопетля.

### Публикация основного потока на Twitch

Основной OBS output использует сцену `Twitch_Output` и обычный Twitch stream key. Для стабильного 1080p60 ориентируйтесь на CBR, H.264/NVENC, 6 Мбит/с и keyframe interval 2 секунды как стартовую конфигурацию; фактические параметры должны соответствовать сети и рекомендациям выбранной платформы.

## Twitch Chat в CleanStream Player (MVP)

В `web/player/` добавлен официальный Twitch Chat Embed рядом с чистым WHEP-видеоплеером. Это встроенный чат исходного Twitch-канала, а не отдельная CleanStream-комната и не собственный relay сообщений.

1. Откройте Player через HTTP(S) web-сервер (не через `file://`).
2. В блоке «Параметры подключения» укажите имя Twitch-канала и нажмите «Подключить / обновить чат».
3. `parent` автоматически берётся из `location.hostname` текущей страницы. Если страница доступна на нескольких доменах или вложена в другой сайт, перечислите дополнительные домены через запятую в поле parent.
4. Для публичного домена используйте HTTPS. На локальном стенде допустим `localhost`.
5. Войдите в Twitch внутри iframe, если хотите отправлять сообщения от своего аккаунта. Кнопка «Открыть чат в Twitch» оставляет запасной путь.

Чат располагается справа от видео на широком экране и ниже видео на узком экране. Его загрузка и отключение не управляют WHEP-соединением. Имя канала и дополнительные parent-домены сохраняются в localStorage этого браузера; токены Twitch не запрашиваются и не сохраняются.

**Ограничения и обязательная ручная проверка:** официальный iframe сохраняет интерфейс и правила Twitch, но CleanStream не получает доступ к DOM чата и не может самостоятельно подтвердить/перерисовать сообщения. После запуска на реальном домене проверьте вход, отправку сообщения из CleanStream в общий Twitch-чат, появление сообщения обратно в Twitch, emotes, subscriber badges, timeout/ban/delete и поведение при отключении/недоступности iframe. События `load` у iframe недостаточно, чтобы считать чат работоспособным. Этот патч не является доказательством успешного end-to-end теста.

## 3. Как проверить WHIP/WHEP отдельно от OBS

После старта `Clean_Source`-публикатора откройте страницу Player и нажмите **Подключиться**. Публикатор отправляет SDP offer методом HTTP POST с `Content-Type: application/sdp` на WHIP endpoint. MediaMTX возвращает SDP answer. Плеер делает обратное для WHEP.

Если соединение не проходит:

- проверьте `docker compose logs -f mediamtx`;
- убедитесь, что endpoint заканчивается на `/whip` или `/whep`;
- проверьте, что браузер использует тот же хост, который указан в `webrtcAdditionalHosts`;
- проверьте UDP-порт 8189;
- на удалённом сервере используйте публичный IP/DNS и TURN при необходимости.

## 4. Промышленная схема: один исходящий encode от стримера

Рекомендуемый поток:

```text
                         STREAMER / OBS
                    Program = Clean_Source only
                               |
                       ONE video encode
                        H.264 + Opus
                               |
                         WHIP / SRT / RTMP
                               |
                               v
                    +---------------------+
                    |  INGEST EDGE        |
                    |  MediaMTX / SRS     |
                    |  auth + stream ID   |
                    +---------------------+
                               |
                    +----------+-----------+
                    |                      |
                    v                      v
             CLEAN BRANCH             AD BRANCH
             no video re-encode       decode + alpha composite
                    |                      |
             MediaMTX WHEP             FFmpeg / GStreamer
                    |                      |
             WebRTC / Opus             NVENC / QSV / VAAPI
                    |                      |
             CleanStream player        RTMPS to Twitch/Kick
                    |                      |
             paid viewers              viewers with banners
```

Стример не кодирует два 1080p60 потока. Один encoded input поступает на сервер. Чистая ветка должна передавать исходное видео без повторного видеокодирования. Рекламная ветка один раз декодирует и кодирует видеоряд после наложения баннеров.

### Протокол и аудиокодеки

Для WebRTC в MediaMTX поддерживаются H.264/VP8/VP9 и Opus/G.722/G.711, но не AAC как обычный WebRTC audio codec. Поэтому:

- предпочтительный новый ingest: OBS → WHIP → MediaMTX, с H.264 + Opus; чистая WHEP-ветка может читать исходный поток;
- если используется RTMP/SRT с H.264 + AAC, для чистой WHEP-ветки потребуется аудиомост AAC → Opus. Скрипт `scripts/run-clean-webrtc-audio-bridge.sh` копирует видео без повторного кодирования и перекодирует только аудио;
- рекламная ветка должна выдавать H.264 + AAC для RTMP ingest платформы.

Не считайте автоматическую смену протокола автоматическим перекодированием: MediaMTX маршрутизирует и преобразует контейнер/транспорт, но не заменяет полноценный transcoder для неподдерживаемых кодеков.

### Прямой WHIP ingest из OBS

Если используемая версия OBS предоставляет WHIP service, настройте:

- Service: `WHIP`;
- Server: HTTPS WHIP endpoint, выданный вашему ingest-узлу для конкретного stream ID;
- основной Program: `Clean_Source`.

Тогда Twitch stream key не хранится на ПК стримера: он хранится на сервере и используется только рекламным output worker. OBS выдаёт один чистый поток.

### FFmpeg: рекламная ветка

В комплекте есть готовый `scripts/run-twitch-overlay.sh`. Скрипт читает локальный RTSP path MediaMTX, накладывает три прозрачных PNG-баннера с ротацией каждые 12 секунд и отправляет результат в RTMP ingest назначения.

Пример запуска на сервере после установки FFmpeg с поддержкой `h264_nvenc`:

```bash
export CLEAN_RTSP_URL='rtsp://127.0.0.1:8554/clean'
read -rsp 'Paste destination RTMP(S) ingest URL including stream key: ' DESTINATION_RTMP_URL
printf '\n'
export DESTINATION_RTMP_URL
export VIDEO_ENCODER='h264_nvenc'
export VIDEO_BITRATE='6000k'
export BUFFER_SIZE='12000k'
./scripts/run-twitch-overlay.sh
unset DESTINATION_RTMP_URL
```

`DESTINATION_RTMP_URL` — секрет. Не коммитьте его в Git, не выводите в логи и храните в Secret Manager/защищённом env-файле с ограниченными правами. Для Kick укажите соответствующий RTMP(S) ingest URL и stream key.

Допустимые `VIDEO_ENCODER`:

- `h264_nvenc` — NVIDIA NVENC;
- `h264_qsv` — Intel Quick Sync;
- `libx264` — программное кодирование через CPU.

Для RTMP/SRT-входа с AAC сначала запустите мост в отдельном процессе. В MediaMTX входной поток должен быть опубликован на path `clean-raw`:

```bash
export SOURCE_RTSP_URL='rtsp://127.0.0.1:8554/clean-raw'
export DESTINATION_RTSP_URL='rtsp://127.0.0.1:8554/clean-web'
./scripts/run-clean-webrtc-audio-bridge.sh
```

Плеер для этой ветки подключается к `http://<mediamtx-host>:8889/clean-web/whep`. Рекламный FFmpeg worker читает исходный `clean-raw`, а не перекодированный `clean-web`.

PNG-креативы лежат в `assets/banner-01.png` … `assets/banner-03.png`. Они являются полноценными тестовыми изображениями и могут быть заменены материалами конкретной кампании. HTML-оверлей `/overlay/` используется локально в OBS; серверный FFmpeg worker использует PNG-креативы, чтобы не запускать отдельный Chromium на каждый поток.

## 5. Сервер: стартовые требования и масштабирование

Это ориентиры для capacity planning, а не гарантии производительности конкретной машины:

- MediaMTX ingest/router без транскодирования: начните с 2–4 vCPU и 4–8 GB RAM; нагрузка обычно определяется сетевым трафиком и количеством сессий, а не видеокодированием.
- Один 1080p60 рекламный compositor: стартовый узел 4–8 современных vCPU, 8–16 GB RAM и GPU с аппаратным H.264 encoder (NVENC/QSV/AMF/VAAPI). Проверьте, что ваша сборка FFmpeg реально содержит выбранный encoder.
- CPU-only `libx264`: стартуйте с 8 vCPU и `veryfast`, затем измеряйте CPU, dropped frames и end-to-end latency. Для сотен потоков такой подход обычно экономически хуже аппаратного кодирования.
- Чистый WebRTC fan-out без transcoding потребляет сеть и ресурсы SFU. Например, 1 000 зрителей по 6 Мбит/с — это около 6 Гбит/с исходящего трафика только на видео, до протокольных накладных расходов.

Оптимизация затрат:

1. Не транскодировать чистую ветку, пока не нужна адаптация качества/кодека.
2. Кодировать рекламную ветку один раз на стримера, а не один раз на зрителя.
3. Использовать аппаратный encoder и фиксированные профили качества.
4. Ввести 720p/480p renditions только по фактическому спросу; дополнительные renditions — отдельная encoder-нагрузка.
5. WebRTC использовать для платных зрителей, которым критична минимальная задержка; для очень больших аудиторий рассмотреть LL-HLS через CDN, если допустима большая задержка.
6. Разделить ingest, SFU, transcoding workers и web/API на разные сервисы. Добавить лимиты параллельных encoder jobs и автоматическое масштабирование по очереди задач.
7. Размещать media nodes ближе к зрителям; TURN использовать как fallback, а не как основной транспорт для всех зрителей.

## 6. Что обязательно добавить перед публичным SaaS

Текущий Docker Compose — локальный тестовый стенд, а не безопасная публичная мультитенантная платформа. Перед открытием портов в интернет нужны:

- TLS/HTTPS для web, WHIP и WHEP; публичный WebRTC endpoint не должен работать с self-signed сертификатом для обычных браузеров;
- TURN (например, coturn) с краткоживущими credentials и лимитами трафика;
- auth на ingest и read: отдельные stream IDs, publisher secret, read token, срок жизни токена и отзыв сессии;
- backend авторизации: проверка оплаты/подписки перед выдачей короткоживущего WHEP Bearer token;
- server-side проверка Telegram Mini App `initData`, если вход осуществляется из TMA;
- изоляция tenant paths, rate limiting, connection limits, квоты на ingest/egress;
- хранение Twitch/Kick stream keys только на сервере в secret storage;
- метрики: active publishers, active viewers, bitrate, packet loss, RTT, reconnects, transcoder queue, GPU utilization, egress bytes;
- мониторинг и автоматическое завершение FFmpeg job после окончания эфира;
- юридическая проверка прав стримера на ретрансляцию контента и рекламных материалов на внешнюю платформу.

MediaMTX умеет внутреннюю, HTTP и JWT-аутентификацию. Для реального SaaS лучше проверять права просмотра в backend и выдавать ограниченный по времени токен, а не использовать один общий пароль для всех зрителей.

## 7. Проверочный чек-лист

### Локальная схема OBS

- [ ] `Clean_Source` не содержит рекламных элементов.
- [ ] `Twitch_Output` содержит `Clean_Source` и Browser Source `/overlay/`.
- [ ] Browser Source имеет размер 1920×1080 и прозрачный фон.
- [ ] Virtual Camera закреплена за `Clean_Source`, а не за Program.
- [ ] Publisher выбирает OBS Virtual Camera.
- [ ] В publisher выбран корректный аудиодевайс; нет эха/двойного звука.
- [ ] OBS отправляет `Twitch_Output` на Twitch.
- [ ] Twitch показывает баннеры, CleanStream player — чистую сцену.
- [ ] При закрытии/перезапуске player WHIP publisher продолжает вещание.

### WebRTC / WHEP

- [ ] WHIP publisher получает HTTP 201/200 и SDP answer.
- [ ] WHEP player получает HTTP 200 и SDP answer.
- [ ] В браузере состояние меняется на `В эфире`.
- [ ] Видео работает в Chrome/Edge и Safari iOS на реальном HTTPS-домене.
- [ ] Проверено подключение из другой сети, не только localhost.
- [ ] Проверены UDP 8189 и TURN fallback.
- [ ] Измерена фактическая задержка glass-to-glass, а не только время WebRTC handshake.
- [ ] После потери сети player переподключается.

### Серверная рекламная ветка

- [ ] FFmpeg получает RTSP исходного clean path.
- [ ] На выходе Twitch виден один из баннеров.
- [ ] Баннеры ротируются каждые 12 секунд.
- [ ] Чистая WHEP-ветка остаётся без баннеров.
- [ ] При отключении publisher worker завершается/перезапускается по политике оркестратора.
- [ ] Нагрузка GPU/CPU, dropped frames и egress находятся в заданных пределах.
- [ ] Twitch stream key отсутствует в коде, Git и клиентском браузере.

## 8. Ссылки на документацию

- MediaMTX: https://mediamtx.org/docs
- OBS Virtual Camera: https://obsproject.com/kb/virtual-camera-guide
- OBS → MediaMTX / WHIP: https://mediamtx.org/docs/publish/obs-studio
- FFmpeg overlay filter: https://ffmpeg.org/ffmpeg-filters.html#overlay
- Twitch broadcasting guidelines: https://help.twitch.tv/s/article/broadcasting-guidelines
