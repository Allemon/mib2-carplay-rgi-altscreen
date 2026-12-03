# CarPlay на Audi Virtual Cockpit: AltScreen V3.8 Fix1 + доповнення форку

[English](README.md) | **Українська** · документація апстріму: [English](README_EN.md) · [简体中文](README_CN.md)

Цей репозиторій — форк **[yuedizhibo/MHI2Q-CarPlay-AltScreen](https://github.com/yuedizhibo/MHI2Q-CarPlay-AltScreen)**
(автори yuedizhibo та Lanye-z) версії **V3.8 Fix1**. Він показує рідну мапу CarPlay на Virtual Cockpit
Audi **MHI2Q** разом зі стрілками маршруту та смугами руху, вкладкою телефону CarPlay на приладці, часом
прибуття в нижньому рядку та карткою маневру від iPhone. Зверху додано кілька можливостей форку; усе
інше — без змін з апстріму.

До жовтня 2026 року тут був гібрид ранньої версії AltScreen та
[luka-dev/mib2q-carplay-rgi](https://github.com/luka-dev/mib2q-carplay-rgi). Тепер обидва апстріми
вміють те, заради чого робився гібрид, тож форк перейшов на AltScreen V3.8, де вже є RGI Java та
рендерер маневрів із цього репозиторію. Останній гібрид — тег `hybrid-final`.

**На власний ризик.** Інсталятор змінює системні файли головного блоку. Повністю прочитайте
[README апстріму](README_EN.md) перед встановленням, зберігайте теку `MMI-Cockpit-Carplay` на SD-карті
(там резервні копії стокових файлів) і ніколи не встановлюйте під час руху.

<p align="center">
  <img src="assets/gallery/vc_altscreen_classic.jpg" width="45%" />
  <img src="assets/gallery/vc_altscreen_sport.jpg" width="45%" /><br />
  <sub>Мапа CarPlay на Virtual Cockpit, Classic та Sport (Audi Q5 FY, MU1329)</sub>
</p>

## Що дає V3.8 Fix1

З апстріму, подробиці в його [журналі змін](README_EN.md#changelog):

- мапа CarPlay на приладці, Classic / Sport, види FULL / SMALL, зум коліщатком керма, 30 fps без фіксованого періоду;
- перетворення NV12 → RGBA на GPU (завантаження CPU блоку приблизно 80 % → 20 %);
- фіксований TCP-порт 6031 у конфігураціях брандмауера: немає чорної приладки після холодного старту та обривів, коли LTE змінює IP;
- після холодного старту другий екран чекає, доки підніметься стокова мапа приладки;
- повний RGI: стрілки поворотів, смуги руху (смуги більше не зникають після початку маршруту);
- дзвінки CarPlay на вкладці телефону приладки, час прибуття після назви вулиці, картка маневру від iPhone;
- INSTALL в один крок із попереднім видаленням старої версії, RESTORE ORIGINAL, аварійне відновлення, карти, скопійовані на Mac.

## Доповнення форку

Зелене меню → `Customization` → `MMI-Cockpit-Carplay`, під пунктами апстріму:

| Пункт меню | Що робить | Коли діє |
|---|---|---|
| `Cluster map area: full / 1200 / 1140 / 1080 px` | Повідомляє iPhone вужчу область (view area) мапи на приладці, від лівого краю. Amap і Baidu ігнорують safe area й ставлять автомобіль правіше від центру view area; вужча область повертає його до середини. Apple / Google Maps орієнтуються на safe area, яка не зсувається. З карткою iPhone (`INSTALL WITH ... CARD`) мінімум — 1140 px. | з наступним підключенням телефону |
| `Cluster map shift: off / Sport test` | Зсуває мапу на приладці на фіксовану величину понад стокове розташування. *Sport test* ставить вид SMALL (кнопка VIEW) на автомобілі з Classic туди, де він у Sport (−476 px). На Sport це вже робить стокова розкладка. | одразу |
| `Dump cluster video to SD (diagnostic)` | Копіює останні кілька МБ отриманого H.264-потоку приладки в `MMI-Cockpit-Carplay/logs/h264/`. Аналіз: `python3 Tools/h264_ring_analyze.py <файл>`. | – |
| `Wireless CarPlay: readiness check` | Перевірка лише на читання перед нативним wireless CarPlay (congobg/MHI2Q_WiFi_CarPlay) і патчем Wi-Fi драйвера (luka-dev): контрольні суми Wi-Fi драйвера, io-pkt, dio_manager, btstack, libairplay і gal проти опублікованих, обгортки інших модів, точка доступу, sshd, вільне місце. Звіт — у `MMI-Cockpit-Carplay/logs/wireless/`, стокові копії — у `MMI-Cockpit-Carplay/backup/wireless-stock/`. На блоці нічого не змінює. | – |
| `Wireless CarPlay: INSTALL / UNINSTALL / status` | Бездротовий CarPlay (BETA), див. розділ нижче. | після перезавантаження |
| `Verbose Java logs: on / off` | Створює або видаляє `/mnt/app/carplay_verbose`: Java HMI пише також INFO (нативні хуки вже роблять це, поки встановлені). RESTORE ORIGINAL його видаляє. | з наступним підключенням телефону |
| `Map bottom edge: normal / 420 / 400 / 380` | Піднімає нижній край safe area приладки з y=450 (V3.8). Google Maps і Waze ставлять автомобіль трохи вище цього краю, тож він піднімається над стоковим нижнім рядком (назва вулиці \| час прибуття). | з наступним підключенням телефону |
| `Card in small view: keep / hide` | Для `INSTALL WITH ... CARD`. *Keep* (типово): екран з карткою телефону лишається і в малому виді, тож VIEW лише змінює область малювання, і мапа більше не перебудовується (стрибки, сірий кадр) на кожне натискання. *Hide*: як у V3.8, у малому виді екран лише з мапою. | з наступним натисканням VIEW |
| `RGI backing: on / off` | *On* (типово): під стрілкою маршруту темна стокова панель KDK, що з'являється і гасне разом зі стрілкою, як до V3.8 Fix1, тож мапа не просвічує крізь панель маневру. *Off*: стрілка просто поверх мапи (V3.8 Fix1). | за 2 с |
| `Nav bar altitude/scale: hide / keep` | *Hide* (типово): поки CarPlay тримає панель приладів, висота й масштаб вбудованої карти в нижній плашці VC передаються як «немає» (як у luka-dev/mib2q-carplay-rgi) і повертаються, коли CarPlay відпускає панель. *Keep*: як у V3.8 (файл `state/navbar-native-keep`). Діє за кілька секунд |
| `REPAIR CONFIG AFTER HYBRID` | Одноразово: повертає стокові `smartphone_integrator.json` / `dio_manager.json` з файлів, підготовлених на SD (`MMI-Cockpit-Carplay/repair-after-hybrid/`), лише з очікуваного зламаного стану і спершу все зберігши. Для блоку, де RESTORE гібрида залишив конфіг, з яким CarPlay не стартує. | після перезавантаження |

Область і зсув зберігаються у встановленому runtime (`/mnt/app/root/carplay-altscreen/state/`), тому
новий INSTALL їх скидає, як і положення картки. Хук пише в лог `ALTAREA_VIEW_WIDTH`, дисплей мапи —
`PHASE=USER_MAP_SHIFT`; обидва потрапляють у логи завантаження на SD.

Зміни в коді невеликі й позначені "MMI-Cockpit-Carplay fork":

| Файл | Зміна |
|---|---|
| `Toolbox/carplay_alt_screen/src/p1404_airplay.c` | `alt_cluster_view_width()`: необов'язкова ширина view area; `alt_safe_height()`: необов'язковий нижній край safe area; `alt_phone_card_mode()`: картка лишається в малому виді |
| `Toolbox/carplay_alt_screen/mirror_display/src/cluster_shift.h`, `main.cpp` | зсув для кожного виду |
| `Toolbox/scripts/cluster_area*.sh`, `cluster_shift*.sh`, `dump_cluster_h264.sh`, `rgi_verbose*.sh` | скрипти GEM |
| `Toolbox/GEM/mqb-carplayAltScreen.esd` | пункти меню вище |
| `Toolbox/scripts/altscreen_restore_apply.sh` | RESTORE видаляє маркер детальних логів |
| `Toolbox/scripts/repair_after_hybrid.sh`, `Tools/prepare_repair_after_hybrid.py` | повернення стокового конфігу після гібрида |
| `Toolbox/carplay_alt_screen/hmi/src/com/luka/carplay/cluster/ClusterLayerController.java` | підкладка RGI під стрілкою (файл-перемикач `state/rgi-backing-off`) |
| `Toolbox/carplay_alt_screen/hmi/src/com/luka/carplay/routeguidance/GatedCombiService.java`, `core/ScreenNavStatusGate.java` | висота й масштаб вбудованої карти ховаються під CarPlay і повертаються після нього (файл-перемикач `state/navbar-native-keep`) |
| `Toolbox/carplay_alt_screen/mirror_display/assets/logo_frames.z` | заставка (`Tools/make_startup_rings.py`, 3,2 с): дуги обертаються навколо чотирьох кілець у протилежні боки й виростають у кільця під час віддалення, зі шлейфами та білим сяйвом, що осідає до м'якого ореолу |

З гібрида не перенесено, бо V3.8 робить це сама: меню розкладки мапи (у V3.8 є `CARD LEFT/TOP/RIGHT`,
а ETA перенесено в нижній рядок), бінарний патч 30 fps, розташування відео на Sport, зум коліщатком,
Java-варіант для MU1003, стоковий тачпад, пропуск у RESTORE файлів, що збігаються з резервною копією.

**Перевірено в автомобілі** (Audi Q5 FY, `MHI2Q_ER_AUG22_P5092`, MU1329, 31.10.2026): встановлення
через `INSTALL WITH RGI` і `INSTALL WITH RGI CARD`, мапа CarPlay на приладці, стрілка маршруту з
підкладкою, заставка з кільцями, нижній край мапи, картка в малому виді (VIEW більше не перебудовує
мапу) та `REPAIR CONFIG AFTER HYBRID` на блоці, який зламав RESTORE гібрида. Ще не перевірено в
автомобілі: область і зсув мапи, дамп H.264.

## Бездротовий CarPlay (BETA)

Нативний wireless CarPlay без адаптера: бездротова частина
[congobg/MHI2Q_WiFi_CarPlay](https://github.com/congobg/MHI2Q_WiFi_CarPlay) (Release 1.0, PolyForm
Noncommercial 1.0.0) разом із хуком V3.8, тож мапа на приладці та RGI мають працювати й через Wi-Fi.
У машині ще не перевірено. Лише для `MHI2Q_ER_AUG22_P5092` / MU1329: установник порівнює `btstack`,
`dio_manager` і `start-ap.sh` з виміряними стоковими файлами і на іншій прошивці відмовляє, нічого не
змінивши.

| Пункт меню | Що робить |
|---|---|
| `Wireless CarPlay: INSTALL (BETA, reboot after)` | Ставить `/mnt/ota/wcp/` (congobg), обгортки `btstack` і `dio_manager` (наш хук першим у `LD_PRELOAD`, далі `librgi_hook.so` лише з модулем `wcp`, `libwcpstart.so` останнім), `start-ap.sh` і `WCP.jar` congobg, блок pf на `uap0` з портами CarPlay і tcp 6031 у всіх `pf*.conf`. Кожен стоковий файл перед заміною копіюється двічі (поруч і в `/mnt/ota/mmi-wireless/stock/`). Збій посередині відкочує все зроблене. |
| `Wireless CarPlay: UNINSTALL (all files back to stock)` | Повертає кожен файл до стокового (перевіряється cksum), прибирає блок pf, `/mnt/ota/wcp`, `WCP.jar`. |
| `Wireless CarPlay: status (read-only)` | Що встановлено, що стокове. |
| `Wireless CarPlay: collect logs to SD (read-only)` | Копіює логи wireless (`/tmp/wcpd.log` тощо; на час BETA install вмикає `/mnt/ota/app/debug_wificp`), процеси, `ifconfig`, точку доступу (пароль замасковано), pf у `MMI-Cockpit-Carplay/logs/wireless/logs_N/`. |
| `Wi-Fi driver patch: INSTALL / RESTORE / status` | Драйвер Marvell 88W8787 з патчем затримок від luka-dev (GPL-3.0; той самий файл, що «5092-full» у congobg): правильне вікно прийому і пакетне пробудження передачі на завантаженому 2,4 ГГц. Лише якщо стоковий драйвер і `io-pkt` — саме P5092 і вже стоїть Wireless CarPlay (його обгортка `btstack` дає аварійний відкат). Стоковий драйвер копіюється двічі. Без меню: файл `MMI-Cockpit-Carplay-WIFIDRV-OFF` у корені SD і два перезавантаження. Діє після перезавантаження. |
| `Wi-Fi 5 GHz: check / try channel 36 / back` | Чи може точка доступу машини працювати на 5 ГГц. *check* лише читає: команди й налаштування `uaputl`, регіон, сканування ефіру через `mlan0` (чи чує радіо мережі на 5 ГГц). *try* ставить канал 36 до перезавантаження й одразу повертає старий, якщо точка не піднялася. *back* повертає канал без перезавантаження. Звіти в `MMI-Cockpit-Carplay/logs/wireless/wifi5_*`. |

Після INSTALL: перезавантажити MMI, видалити iPhone в машині й машину в iPhone, сполучити заново й
дозволити CarPlay. Wi-Fi машини має бути увімкнений.

**Аварійний відкат без меню** (якщо HMI не стартує): файл `MMI-Cockpit-Carplay-WIRELESS-OFF` у корені
SD-карти, перезавантаження. Обгортка `btstack` протягом 3 хв після старту знаходить файл, запускає
uninstall з `/mnt/ota/mmi-wireless` і пише лог поруч (`...WIRELESS-OFF.log`, файл стає `.done`).

Перемикачі: `/mnt/ota/app/bthook_off` (Bluetooth повністю стоковий), `/mnt/ota/app/wcp_noboot`
(демони не стартують), `state/wireless-cluster.off` (Wi-Fi сесія без хука V3.8: щоб відрізнити
проблему ланцюжка від проблеми wireless).

**Перед INSTALL / RESTORE самого V3.8 спершу `Wireless CarPlay: UNINSTALL`**, потім знову
`Wireless CarPlay: INSTALL`. RESTORE V3.8 після відновлення звіряє `dio_manager` і `pf*.conf` зі своїми
стоковими копіями й відмовить, поки стоять обгортка й блок pf. Патч Wi-Fi драйвера (luka-dev) сюди
не входить. Файли congobg у репозиторій не потрапляють: `scripts/stage_wireless.sh` завантажує їх на
закріпленому коміті з перевіркою SHA-256 під час збирання карти (`WIRELESS=0` — карта без них).

## Збирання SD-карти

Потрібен Docker і стоковий HMI jar вашого блоку (для JAR). Форк перезбирає лише три бінарники, які
змінює; `libcarplay_rgi_meta.so` і `maneuver_render` беруться з релізу V3.8 Fix1 апстріму, кожен
перевіряється за `SHA256SUMS-SD.txt`.

| Бінарник | Тулчейн |
|---|---|
| `libcarplay_altscreen.so` | Debian clang/LLD 19.1.7 в образі з `docker/hook.Dockerfile` (автоматично). Незмінені джерела апстріму дають ним побайтно ту саму бібліотеку, що в релізі. |
| `carplay-alt111-mirror-display` | QNX 6.5 SDP + GCC 8.5, образ `qnx65-armv7-toolchain` з [luka-dev/qnx65-armv7-toolchain](https://github.com/luka-dev/qnx65-armv7-toolchain), збирається один раз. Джерела апстріму, зібрані ним, проходять перевірки маркерів апстріму й підключають ті самі бібліотеки, але побайтно не збігаються з релізом: апстрім використав іншу збірку GCC 8.5, наша підтягує допоміжні функції libgcc з цього образу (+316 байт коду). |
| `carplay_hook-basevideo3.jar` | `scripts/build_hmi_jar.sh`: javac 1.8 в `eclipse-temurin:8`, проти релізного JAR апстріму та вашого стокового HMI jar (`STOCK_JAR=`, типово `~/Tools/jxe2jar/out/MU1329-base.jar`). Спершу компілює версію апстріму кожного зміненого класу й вимагає байтів релізного JAR, потім замінює лише ці класи. |

```sh
git clone https://github.com/luka-dev/qnx65-armv7-toolchain
(cd qnx65-armv7-toolchain && ./host-scripts/qnx-run.sh build 8.5 && docker tag qnx65-armv7-toolchain:8.5 qnx65-armv7-toolchain:latest)
```

```sh
./scripts/build_sd.sh                       # build/native/ + build/sd/ (реліз V3.8 Fix1 завантажується один раз)
SD=/Volumes/SDCARD ./scripts/build_sd.sh    # і записати на карту
./scripts/run_checks.sh                     # перевірки на комп'ютері: скрипти, меню GEM, парсер зсуву, компіляція під ARM
```

`build/sd/` — повна карта: MIB2 Toolbox з `sd_base/` (як у релізі V3.8 Fix1) плюс оверлей AltScreen і
файли форку, з `SHA256SUMS-SD.txt`. `SD=` замінює `Toolbox/carplay_alt_screen/` на карті й ніколи не
чіпає `MMI-Cockpit-Carplay/`.

## Встановлення

Як описано в апстрімі ([Installation and testing](README_EN.md#installation-and-testing)): зелене меню
`MQBCoding → Update Toolbox`, далі один із пунктів `INSTALL WITH ...` у `MMI-Cockpit-Carplay`, дочекатися
`RESULT: SUCCESS`, один раз перезавантажити головний блок.

### Перехід із гібрида

Гібрид встановлював RGI-хук luka поруч з AltScreen (`rgi_companion.sh`). Автоматичне видалення V3.8 не
знає цих файлів і відмовить. Тому:

1. Зі **старою** картою: `MMI-Cockpit-Carplay → RESTORE ORIGINAL`, дочекатися `RESULT`, перезавантажити.
2. Записати нову карту через `SD=... ./scripts/build_sd.sh` (скрипт зупиниться, якщо на карті ще є
   `Toolbox/carplay_alt_screen/rgi/` гібрида; видаліть цю теку після кроку 1). Теку `MMI-Cockpit-Carplay/` залишити.
3. `MQBCoding → Update Toolbox`, переконатися, що меню показує `Version: V3.8 Fix1 + fork ...`, і виконати INSTALL.

Якщо INSTALL зупиняється на кроці 1 з *Stock backup does not match this head unit*, а в лозі
`trusted original backup unavailable; project/legacy configuration remains`, або CarPlay взагалі не
стартує після RESTORE гібрида: «оригінальну» копію гібрида знято поверх попередньої установки, тож
RESTORE повернув конфіг, який запускає CarPlay через уже видалений `/mnt/app/root/hooks/carplay_startup.sh`
гібрида. Лікується пунктом `REPAIR CONFIG AFTER HYBRID`:

1. Знайдіть копію, зняту **до** гібрида: `MMI-Cockpit-Carplay/backup/ORIGINAL/files/` зі старішої карти
   або її копії (установка лише AltScreen підходить).
2. Підготуйте файли на новій карті:

   ```sh
   python3 Tools/prepare_repair_after_hybrid.py \
       --broken /Volumes/<карта гібрида>/MMI-Cockpit-Carplay/backup/ORIGINAL/files \
       --clean <старіша копія>/MMI-Cockpit-Carplay/backup/ORIGINAL/files \
       --out /Volumes/<нова карта>/MMI-Cockpit-Carplay/repair-after-hybrid
   ```

3. В авто: `REPAIR CONFIG AFTER HYBRID` → `RESULT: SUCCESS` → перезавантаження → перевірити, що стоковий
   CarPlay працює → INSTALL. Скрипт діє лише тоді, коли файли на блоці точно в очікуваному зламаному
   стані, і спершу зберігає все, що змінює, у `repair-after-hybrid/before_<n>/`.

## Ліцензії

Як в апстрімі (див. [NOTICE.md](Toolbox/carplay_alt_screen/NOTICE.md)): хук AltScreen, дисплей мапи,
скрипти, зелене меню та документація — під
[PolyForm Noncommercial 1.0.0 + додаткові умови](Toolbox/carplay_alt_screen/LICENSE.ADDITIONAL-TERMS.md):
безкоштовно для особистого використання, продавати не можна. Java HMI та RGI (`hmi/`, `rgi_native/`,
`rgi_renderer/`) — GPL-3.0. MIB2 Toolbox у `sd_base/` — MIT ([jilleb/mib2-toolbox](https://github.com/jilleb/mib2-toolbox)).
Зміни форку мають ліцензію тієї частини, яку змінюють.

## Подяки

[yuedizhibo](https://github.com/yuedizhibo) та [Lanye-z](https://github.com/Lanye-z) (CarPlay AltScreen),
[luka-dev](https://github.com/luka-dev) (route guidance, телефонія, QNX-тулчейн),
[jilleb](https://github.com/jilleb/mib2-toolbox) (MIB2 Toolbox).
