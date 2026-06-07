-- ================================================================
--  weapon_test_cfg.lua
--  Конфиг для тестирования оружия (/wtest)
--
--  Используй /wtest <категория> чтобы заспавнить группу оружия
--  рядом с собой. Смотри — выбирай что хочешь в сундуки!
--
--  Категории:
--    /wtest muskets      — мушкеты
--    /wtest rifles       — нарезные ружья / карабины
--    /wtest pistols      — пистолеты
--    /wtest swords       — сабли / мечи
--    /wtest axes         — топоры / крестьянское оружие
--    /wtest polearms     — копья / пики
--    /wtest throwables   — гранаты и т.п.
--    /wtest tools        — прочее (бинты, лопата, подзорная труба...)
--    /wtest all          — ВСЁ оружие (много предметов!)
-- ================================================================

return {

  -- ── МУШКЕТЫ (основное пехотное оружие) ──────────────────────────
  muskets = {
    { id = 38,  name = "Charleville (французский мушкет)" },
    { id = 40,  name = "Versailles (французский мушкет обл.)" },
    { id = 42,  name = "Brown Bess (британский мушкет)" },
    { id = 44,  name = "Musket 1808 (русский мушкет)" },
    { id = 46,  name = "Austrian Musket (австрийский мушкет)" },
    { id = 48,  name = "Potsdam Musket (прусский мушкет)" },
    { id = 50,  name = "Prussian Musket 1806 (прусский мушкет)" },
    { id =  7,  name = "French Mousqueton (кавалерийский мушкетон)" },
    { id = 10,  name = "French Mousqueton Light (лёгкий мушкетон)" },
    { id = 13,  name = "French Dragoon Musket (драгунский мушкет Франция)" },
    { id = 16,  name = "Russian Dragoon Musket (драгунский мушкет Россия)" },
    { id = 163, name = "Training Musket (учебный мушкет)" },
  },

  -- ── НАРЕЗНЫЕ РУЖЬЯ И КАРАБИНЫ ────────────────────────────────────
  rifles = {
    { id = 28,  name = "Baker Rifle (британская штуцер)" },
    { id = 26,  name = "Russian Rifle 1805 (русская штуцер)" },
    { id = 19,  name = "Russian Cavalry Stutzer 1803 (кав. штуцер)" },
    { id = 20,  name = "Russian Gusarskiy Karabin (гусарский карабин)" },
    { id = 23,  name = "British Carbine (британский карабин)" },
    { id = 30,  name = "Sniper Rifle (снайперская винтовка)" },
    { id = 31,  name = "Blunderbuss (обрез / блундербасс)" },
  },

  -- ── ПИСТОЛЕТЫ ────────────────────────────────────────────────────
  pistols = {
    { id =  1,  name = "French Cav Pistol (французский кав. пистолет)" },
    { id =  2,  name = "French Officer Pistol (французский офицерский пистолет)" },
    { id =  3,  name = "French Pistol 1766 (французский пистолет 1766)" },
    { id =  4,  name = "French Pistol 1777 (французский пистолет 1777)" },
    { id =  5,  name = "Russian Pistol (русский пистолет)" },
    { id =  6,  name = "British Pistol (британский пистолет)" },
  },

  -- ── САБЛИ, МЕЧИ, ШПАГИ ──────────────────────────────────────────
  swords = {
    { id = 52,  name = "French Art Officer Sword (французская арт. шпага)" },
    { id = 53,  name = "French Carabineer Sword (карабинерский меч)" },
    { id = 54,  name = "French Briquet Garde (бригет гвардии)" },
    { id = 55,  name = "French Light Cav Sabre Garde (лёгкая кав. сабля гвардии)" },
    { id = 56,  name = "French Heavy Cav Sabre Garde (тяжёлая кав. сабля гвардии)" },
    { id = 57,  name = "French Inf Officer Sabre Garde (офицерская сабля гвардии)" },
    { id = 58,  name = "French Heavy Cav Off Sabre (тяжёлая офицерская кав. сабля)" },
    { id = 59,  name = "French Inf Officer Sabre (пехотная офицерская сабля)" },
    { id = 60,  name = "French Light Cav Off Sabre (лёгкая офицерская кав. сабля)" },
    { id = 61,  name = "French Light Inf Off Sabre (лёгкая пехотная офицерская)" },
    { id = 62,  name = "French Line Cav Sabre (линейная кав. сабля)" },
    { id = 63,  name = "French Briquet (французский бригет)" },
    { id = 64,  name = "French Light Cav Sabre (лёгкая кав. сабля)" },
    { id = 65,  name = "French Sappeur Sword (французский сапёрный меч)" },
    { id = 66,  name = "Russian Sabre 1798 (русская сабля 1798)" },
    { id = 67,  name = "Russian Sabre 1809 (русская сабля 1809)" },
    { id = 68,  name = "Russian Sword 1810 (русский меч 1810)" },
    { id = 69,  name = "Russian Guard Sword 1799 (русский гвардейский меч 1799)" },
    { id = 70,  name = "Russian Briquet 1807 (русский бригет 1807)" },
    { id = 71,  name = "Russian Jaeger Bayonet (русский егерский штык)" },
    { id = 73,  name = "Russian Officer Sword (русская офицерская шпага)" },
    { id = 78,  name = "Russian Kindjal (русский кинжал)" },
    { id = 79,  name = "Russian Guard Officer Sword (гвардейская офицерская шпага)" },
    { id = 80,  name = "Russian Sappeur Dagger (сапёрский кинжал)" },
    { id = 84,  name = "British Highlander Officer Sword (горская офицерская шпага)" },
    { id = 85,  name = "British Heavy Cav Sword (тяжёлая кав. шпага)" },
    { id = 86,  name = "British Light Cav Sabre (лёгкая кав. сабля)" },
    { id = 87,  name = "British Baker Bayonet (штык к Baker Rifle)" },
    { id = 90,  name = "British Officer Sword (британская офицерская шпага)" },
    { id = 91,  name = "Austrian Infantry Briquet (австрийский бригет)" },
    { id = 93,  name = "Austrian Jaeger Bayonet (австрийский егерский штык)" },
    { id = 99,  name = "Training Officer Sword (учебная офицерская шпага)" },
    { id = 100, name = "Training Heavy Sword (учебная тяжёлая шпага)" },
    { id = 101, name = "Training Light Sabre (учебная лёгкая сабля)" },
  },

  -- ── ТОПОРЫ И КРЕСТЬЯНСКОЕ ОРУЖИЕ ─────────────────────────────────
  axes = {
    { id = 75,  name = "Russian Peasant Axe (крестьянский топор)" },
    { id = 82,  name = "Russian Peasant Knife (крестьянский нож)" },
    { id = 83,  name = "Russian Peasant Serp (серп)" },
    { id = 98,  name = "Russian Peasant Axe Landwehr (топор ландвер)" },
    { id = 228, name = "Sapper Axe (сапёрный топор)" },
    { id = 229, name = "Sapper Axe Rus (русский сапёрный топор)" },
    { id = 76,  name = "Broken Bottle (разбитая бутылка)" },
    { id = 140, name = "Russian Peasant Club (дубина)" },
    { id = 141, name = "Russian Peasant Birch Club (берёзовая дубина)" },
    { id = 143, name = "Russian Peasant Kuvalda (кувалда)" },
    { id = 144, name = "Russian Peasant 2-handed Axe (двуручный топор)" },
    { id = 138, name = "Birch Trunk (берёзовый ствол)" },
  },

  -- ── КОПЬЯ, ПИКИ, ДРЕВКОВОЕ ОРУЖИЕ ────────────────────────────────
  polearms = {
    { id = 127, name = "French Lance (французское копьё)" },
    { id = 128, name = "Prussian Lance (прусское копьё)" },
    { id = 129, name = "Austrian Lance (австрийское копьё)" },
    { id = 130, name = "Saxon Lance (саксонское копьё)" },
    { id = 131, name = "Russian Cossack Pike (казацкая пика)" },
    { id = 132, name = "Russian Lancer Pike (уланская пика)" },
    { id = 133, name = "Russian Opolcheniye Pike (ополченческая пика)" },
    { id = 134, name = "Russian Peasant Kosa (коса)" },
    { id = 135, name = "Russian Peasant Fork (вилы)" },
    { id = 136, name = "Russian Peasant Pitchfork (деревянные вилы)" },
    { id = 137, name = "Russian Peasant Sap (дрын/кол)" },
    { id = 139, name = "Russian Peasant Kosa 2 (коса 2)" },
    { id = 142, name = "Russian Peasant Pike (крестьянская пика)" },
    { id = 145, name = "Russian Peasant Rogatina (рогатина)" },
  },

  -- ── ГРАНАТЫ / ВЗРЫВЧАТКА ─────────────────────────────────────────
  throwables = {
    { id = 227, name = "Grenade (граната)" },
    { id = 233, name = "French Bomb (французская бомба)" },
    { id = 121, name = "Explosive Bullets (взрывные пули)" },
  },

  -- ── ПРОЧЕЕ / ИНСТРУМЕНТЫ ──────────────────────────────────────────
  tools = {
    { id = 216, name = "Spyglass (подзорная труба)" },
    { id = 226, name = "Bandages (бинты)" },
    { id = 224, name = "Cane (трость)" },
    { id = 231, name = "Shovel (лопата)" },
    { id = 230, name = "Construction Hammer (строительный молоток)" },
    { id = 117, name = "Bullets (пули)" },
    { id = 118, name = "Pistol Ammo (пистолетные патроны)" },
    { id = 126, name = "Rockets (ракеты)" },
    { id = 213, name = "Cannon Lighter (запал пушки)" },
    { id = 214, name = "Ramrod (шомпол)" },
  },
}
