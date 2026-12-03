/* ==========================================================================
   KongComic v2.0 — Ink & Gallery Interactive Prototype Engine (12 Screens)
   Covers all 16 pages from 1.5K Android 15 screenshots with unified layout
   ========================================================================== */

(function () {
  "use strict";

  const ICONS = {
    search: `<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round"><circle cx="11" cy="11" r="7"/><path d="M20 20l-3.5-3.5"/></svg>`,
    settings: `<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06A1.65 1.65 0 0 0 4.68 15a1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06A1.65 1.65 0 0 0 9 4.68a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06A1.65 1.65 0 0 0 19.4 9c.26.6.85 1 1.51 1H21a2 2 0 1 1 0 4h-.09c-.66 0-1.25.4-1.51 1z"/></svg>`,
    grid: `<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="7" height="7" rx="2"/><rect x="14" y="3" width="7" height="7" rx="2"/><rect x="3" y="14" width="7" height="7" rx="2"/><rect x="14" y="14" width="7" height="7" rx="2"/></svg>`,
    heart: `<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><path d="M20.84 4.61a5.5 5.5 0 0 0-7.78 0L12 5.67l-1.06-1.06a5.5 5.5 0 0 0-7.78 7.78l1.06 1.06L12 21.23l7.78-7.78 1.06-1.06a5.5 5.5 0 0 0 0-7.78z"/></svg>`,
    heartFill: `<svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor"><path d="M20.84 4.61a5.5 5.5 0 0 0-7.78 0L12 5.67l-1.06-1.06a5.5 5.5 0 0 0-7.78 7.78l1.06 1.06L12 21.23l7.78-7.78 1.06-1.06a5.5 5.5 0 0 0 0-7.78z"/></svg>`,
    home: `<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><path d="M3 10.5L12 3l9 7.5V20a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 20v-9.5z"/></svg>`,
    compass: `<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><polygon points="16.24 7.76 14.12 14.12 7.76 16.24 9.88 9.88 16.24 7.76"/></svg>`,
    clock: `<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg>`,
    back: `<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M15 18l-6-6 6-6"/></svg>`,
    chevron: `<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M9 18l6-6-6-6"/></svg>`,
    play: `<svg width="15" height="15" viewBox="0 0 24 24" fill="currentColor"><polygon points="6 4 20 12 6 20 6 4"/></svg>`,
    download: `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="7 10 12 15 17 10"/><line x1="12" y1="15" x2="12" y2="3"/></svg>`,
    share: `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><circle cx="18" cy="5" r="3"/><circle cx="6" cy="12" r="3"/><circle cx="18" cy="19" r="3"/><line x1="8.59" y1="13.51" x2="15.42" y2="17.49"/><line x1="15.41" y1="6.51" x2="8.59" y2="10.49"/></svg>`,
    refresh: `<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>`,
    folder: `<svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><path d="M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5l2 3h9a2 2 0 0 1 2 2z"/></svg>`,
    image: `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="18" height="18" rx="3"/><circle cx="8.5" cy="8.5" r="1.5"/><path d="M21 15l-5-5L5 21"/></svg>`,
    globe: `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><line x1="3" y1="12" x2="21" y2="12"/><path d="M12 3a14 14 0 0 1 0 18 14 14 0 0 1 0-18z"/></svg>`,
    book: `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><path d="M2 5.5A2.5 2.5 0 0 1 4.5 3H12v17H4.5A2.5 2.5 0 0 0 2 22V5.5z"/><path d="M22 5.5A2.5 2.5 0 0 0 19.5 3H12v17h7.5a2.5 2.5 0 0 1 2.5 2V5.5z"/></svg>`,
    palette: `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><circle cx="8.5" cy="10" r="1.1" fill="currentColor"/><circle cx="12" cy="7.5" r="1.1" fill="currentColor"/><circle cx="15.5" cy="10" r="1.1" fill="currentColor"/><path d="M12 21a2.5 2.5 0 0 0 0-5h-1.2a1.8 1.8 0 0 1 0-3.6H12"/></svg>`,
    sun: `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M6.34 17.66l-1.41 1.41M19.07 4.93l-1.41 1.41"/></svg>`,
    list: `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round"><line x1="8" y1="6" x2="21" y2="6"/><line x1="8" y1="12" x2="21" y2="12"/><line x1="8" y1="18" x2="21" y2="18"/><circle cx="4" cy="6" r="1" fill="currentColor"/><circle cx="4" cy="12" r="1" fill="currentColor"/><circle cx="4" cy="18" r="1" fill="currentColor"/></svg>`,
    scrollMode: `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round"><rect x="6" y="3" width="12" height="18" rx="2.5"/><path d="M12 8v8M9.5 13.5L12 16l2.5-2.5"/></svg>`,
    check: `<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><polyline points="20 6 9 17 4 12"/></svg>`,
    cloud: `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><path d="M18 10h-1.26A8 8 0 1 0 9 20h9a5 5 0 0 0 0-10z"/></svg>`,
    shield: `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/></svg>`,
    prev: `<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="15 18 9 12 15 6"/></svg>`,
    next: `<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="9 18 15 12 9 6"/></svg>`,
    layers: `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><polygon points="12 2 2 7 12 12 22 7 12 2"/><polyline points="2 17 12 22 22 17"/><polyline points="2 12 12 17 22 12"/></svg>`,
    sliders: `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round"><line x1="4" y1="21" x2="4" y2="14"/><line x1="4" y1="10" x2="4" y2="3"/><line x1="12" y1="21" x2="12" y2="12"/><line x1="12" y1="8" x2="12" y2="3"/><line x1="20" y1="21" x2="20" y2="16"/><line x1="20" y1="12" x2="20" y2="3"/><circle cx="4" cy="12" r="2"/><circle cx="12" cy="10" r="2"/><circle cx="20" cy="14" r="2"/></svg>`,
    sort: `<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M7 15l5 5 5-5M7 9l5-5 5 5"/></svg>`,
    plus: `<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><line x1="12" y1="5" x2="12" y2="19"/><line x1="5" y1="12" x2="19" y2="12"/></svg>`,
    link: `<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round"><path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/><path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/></svg>`
  };

  const COMICS = [
    {
      id: "fox",
      title: "青丘女帝：夫君要造反",
      author: "天绘神画",
      source: "51漫画",
      status: "连载中",
      latest: "第124话",
      currentEp: "第1话 妖狐觉醒",
      progress: 12,
      updated: "2026-11-09",
      cover: "./assets/cover_fox.jpg",
      tags: ["古风", "奇幻", "恋爱"],
      region: "国产漫画",
      updatedNew: true,
      desc: "【每周一、周四更新】青梅竹马，彼此相悦，本以为能够携手一生，没想到相遇的开始就是被人早已安排好的阴谋。三世纠葛，相爱相杀，重归青丘的女帝这次决定亲手改写命运。"
    },
    {
      id: "mecha",
      title: "星渊机甲录：零号机师",
      author: "苍岚工作室",
      source: "51漫画",
      status: "连载中",
      latest: "第38话",
      currentEp: "第18话 雨夜突围",
      progress: 48,
      updated: "2026-11-28",
      cover: "./assets/cover_mecha.jpg",
      tags: ["科幻", "机甲", "热血"],
      region: "日本漫画",
      updatedNew: true,
      desc: "在永不停歇的酸雨都市顶层，被除名的王牌机师重新启动尘封十年的白色零号机，只为找回失落在轨道环上的记忆碎片。"
    },
    {
      id: "abyss",
      title: "深渊融接：烬月剑士",
      author: "墨鸦社",
      source: "18漫画",
      status: "连载中",
      latest: "第86话",
      currentEp: "第42话 碎月峡谷",
      progress: 64,
      updated: "2026-11-27",
      cover: "./assets/cover_abyss.jpg",
      tags: ["奇幻", "热血", "悬疑推理"],
      region: "日本漫画",
      updatedNew: false,
      desc: "当黑曜石巨月在苍穹碎裂，深渊裂隙吞没七座边城。背负余烬之刃的流浪剑士踏入灰烬峡谷，寻找最后一枚封印火种。"
    },
    {
      id: "dragon",
      title: "龙女回归了",
      author: "清霜漫研",
      source: "51漫画",
      status: "连载中",
      latest: "第52话",
      currentEp: "第12话 樱夜契约",
      progress: 26,
      updated: "2026-11-25",
      cover: "./assets/cover_dragon.svg",
      tags: ["都市", "奇幻", "恋爱生活"],
      region: "韩国漫画",
      updatedNew: true,
      desc: "沉睡千年的末裔龙女在现代霓虹都市苏醒，却发现昔日宿敌成了楼下便利店的夜班店长，一场啼笑皆非的契约同居就此展开。"
    },
    {
      id: "cafe",
      title: "叫我森先生",
      author: "南木晴子",
      source: "51漫画",
      status: "已完结",
      latest: "全422话",
      currentEp: "第108话 橘猫与手冲",
      progress: 82,
      updated: "2026-10-18",
      cover: "./assets/cover_cafe.svg",
      tags: ["治愈日常", "都市"],
      region: "日本漫画",
      updatedNew: false,
      desc: "巷口那家总飘着浅烘豆香的旧漫书屋里，戴圆框眼镜的森先生和一只爱睡在单行本上的胖橘猫，静静倾听每位来客的心事。"
    },
    {
      id: "crane",
      title: "白夜行歌：朱日孤松",
      author: "松间月",
      source: "51漫画",
      status: "已完结",
      latest: "全68话",
      currentEp: "第5话 云海问道",
      progress: 15,
      updated: "2026-11-02",
      cover: "./assets/cover_crane.svg",
      tags: ["古风", "悬疑推理"],
      region: "国产漫画",
      updatedNew: false,
      desc: "一纸朱印密信将退隐山林的画师卷入前朝秘案。水墨群峰之间，丹顶鹤掠过落日，真相藏在未干的松烟墨里。"
    }
  ];

  const CHAPTERS = [
    { id: 0, label: "预告 · 命运伊始", state: "read" },
    { id: 1, label: "第1话 妖狐觉醒", state: "current" },
    { id: 2, label: "第2话 小妖思南", state: "downloaded" },
    { id: 3, label: "第3话 不是萧易水？", state: "unread" },
    { id: 4, label: "第4话 不会让你有事", state: "unread" },
    { id: 5, label: "第5话 面具下的真相", state: "unread" },
    { id: 6, label: "第6话 青丘故人归", state: "unread" },
    { id: 7, label: "第7话 红枫夜宴", state: "unread" }
  ];

  const ACCENT_PRESETS = [
    { id: "default", name: "默认朱砂", color: "#D4381B" },
    { id: "coral", name: "炽珊瑚", color: "#FF453A" },
    { id: "rose", name: "胭脂玫", color: "#E63963" },
    { id: "violet", name: "罗兰紫", color: "#9C5CE6" },
    { id: "jade", name: "竹翠绿", color: "#229A58" },
    { id: "cobalt", name: "霁海蓝", color: "#1A73E8" },
    { id: "amber", name: "琥珀金", color: "#D68C00" },
    { id: "teal", name: "青瓷蓝", color: "#0D9488" }
  ];

  const SCREEN_ORDER = [
    { id: "home", name: "01 主页", tag: "Home" },
    { id: "categories", name: "02 分类", tag: "Category" },
    { id: "favorites", name: "03 收藏", tag: "Shelf" },
    { id: "explore", name: "04 发现", tag: "Explore" },
    { id: "history", name: "05 历史", tag: "History" },
    { id: "search", name: "06 搜索", tag: "Search" },
    { id: "settings", name: "07 设置总览", tag: "Settings" },
    { id: "reading_settings", name: "08 阅读与翻页", tag: "Reader UI" },
    { id: "appearance", name: "09 外观主题", tag: "Theme" },
    { id: "download_import", name: "10 下载与导入", tag: "Download" },
    { id: "comic_sources", name: "11 漫画源管理", tag: "Sources" },
    { id: "detail", name: "12 详情与阅读", tag: "Detail" },
    { id: "reader", name: "13 沉浸阅读器", tag: "Reader" }
  ];

  const SCREEN_SPECS = {
    home: {
      badge: "对应 01_home.png",
      title: "主页 — 堆叠英雄卡 × 2×2 Bento 快捷阵",
      lead: "优化旧版「顶部 4 个灰胶囊 + 下方整屏空白」的失衡布局：保留招牌堆叠英雄封面并加入封面氛围光，下方收整为 2×2 Bento 快捷入口卡与「最近在看」横架。",
      points: [
        ["保留并升级堆叠英雄封面", "三叠封面保留 2px 主题层间缝（kcStackSeamWidth），支持点按左右副卡切换，主卡底部内嵌极细阅读进度。"],
        ["2×2 Bento 卡片替代孤立胶囊", "追更 / 本地 / 图片收藏 / 漫画源各自落在纯白抬升卡上，统一用圆角图标块 + 状态点传达实时数量。"],
        ["空态亦有呼吸与引导", "切到「空态」可见：保留顶部 Bento 入口，下方用真实 chibi 吉祥物引导去发现页，彻底消除大片死白。"]
      ]
    },
    categories: {
      badge: "对应 02_categories.png",
      title: "分类 — 终结 12 色高饱和糖果标签云",
      lead: "将旧版紫/绿/青/粉/红乱撞的 12 色标签云，统一为「分组圆角卡片 + 中性宣纸芯片 + 单一朱砂激活态」，扫读效率与高级感大幅跃升。",
      points: [
        ["单一强调色纪律", "所有未选标签统一走 surfaceTonal（#F0ECE6 / #252023 / #1A1A1A），只有当前选中的筛选条件点亮品牌朱砂色。"],
        ["筛选结果同屏即时反馈", "地区 / 题材 / 进度按分组圆角卡收束，下方直接联动显示匹配作品数与预览网格，不再显得空洞。"]
      ]
    },
    favorites: {
      badge: "对应 03_favorites.png",
      title: "收藏 — 文件夹胶囊条 × 追更书架",
      lead: "将文件夹切换、追更角标与空态引导统一进「墨纸画廊」体系，支持一键切换「正常书架」与「空态吉祥物」。",
      points: [
        ["轻量文件夹胶囊条", "全部 / 追更中 / 完结典藏 / +新建 同排紧凑排布，与发现页源切换条共享同一套 KcPillChip 规范。"],
        ["克制的右上角更新微标", "有新话时仅在右上角点亮小巧朱砂「更新」胶囊，不遮挡封面主视觉。"]
      ]
    },
    explore: {
      badge: "对应 04 / 13_explore.png",
      title: "发现 — 去贴纸化封面墙 × 编辑精选卡",
      lead: "彻底消除旧版封面左上角厚重灰棕贴纸与生硬底条，用底缘轻盈渐隐遮罩 + 2.5dp 朱砂细进度线把视觉中心完全交还给漫画封面。",
      points: [
        ["编辑精选横卡打破单调网格", "首屏加入不对称焦点推荐卡，解决双列网格从头到尾缺乏视觉锚点的问题。"],
        ["封面去贴纸化与异常重试隔离", "切至「封面重试」可见：失败占位采用居中字标 + 克制重试胶囊，再也不会与右下角回顶 FAB 碰撞重叠。"]
      ]
    },
    history: {
      badge: "对应 05_history.png",
      title: "历史 — 聚焦续看主卡 × 时间分组流",
      lead: "修复旧版续看卡左侧灰框无图、下方单卡空旷的问题：顶部高亮展示带真实封面的续看主卡，下方按时间胶囊与分组圆角列表清晰归档。",
      points: [
        ["真实封面缩略图 + 进度条", "一眼看清上次读到哪一话、百分之多少，点按「继续阅读」直达阅读器。"],
        ["紧凑分组列表替代稀疏大卡", "今天 / 近 7 天按分组圆角卡片收纳，单屏可容纳 3 倍历史记录，查找效率更高。"]
      ]
    },
    search: {
      badge: "对应 06_search.png",
      title: "搜索 — 去掉臃肿外框 × 补齐最近与热门检索",
      lead: "解决旧版「三个小胶囊外面套一个巨大空框 + 下方 70% 空白」的尴尬布局：搜索框与源范围紧凑一体，补齐最近搜索、热门题材与离线书架快搜。",
      points: [
        ["一体化搜索头 + 紧凑源筛选", "去掉无意义的大号空心描边外框，搜索源胶囊紧贴输入框下方自然展开。"],
        ["填补首屏信息断层", "新增最近搜索芯片与「离线收藏 / 历史快搜」分组卡片，进入搜索页即有明确落脚点。"]
      ]
    },
    settings: {
      badge: "对应 07_settings.png",
      title: "设置总览 — 暖纸画布 × 纯白分组圆角卡片",
      lead: "将旧版整页纯白平铺、缺乏边界的长列表，重构为落在 #F8F6F3 暖宣纸画布上的 18dp 纯白分组圆角卡，所有二级设置页共享同一套容器语言。",
      points: [
        ["图标柔和底座 + 右侧状态值胶囊", "每个设置项图标置于 34dp 圆角柔底方块内，关键当前值以胶囊直观透出。"],
        ["严守末行无分隔线规则", "分组卡内行间用 0.8dp 发丝线，最末一行严格不画底线（对齐 DESIGN.md §4）。"]
      ]
    },
    reading_settings: {
      badge: "对应 08 / 09 阅读与翻页设置",
      title: "阅读与翻页设置 — 内缩滑块 × 统一值胶囊",
      lead: "修复旧版 08/09 页滑块圆点贴死屏幕最左缘、行间全宽灰线杂乱的问题：将「阅读布局」「图片与缩放」「翻页与界面」收进分组圆角卡，滑块左右内缩 14dp。",
      points: [
        ["滑块不再贴边裁切", "滑块轨道与数值胶囊（100% / 0% / 4 页）共同包裹在分组卡内，视觉整洁、拖拽不误触系统返回手势。"],
        ["阅读与翻页一屏贯通", "把高频的阅读模式、自动条漫、双击缩放、点击翻页与音量键翻页按逻辑分组，查找无需来回迷路。"]
      ]
    },
    appearance: {
      badge: "对应 10_appearance.png",
      title: "外观主题 — 实时联动的三态预览卡 × 主题色板",
      lead: "精修旧版外观页预览卡与色点排布：三张微缩界面卡精准映射真实 token 色值，点击任意卡片或下方 8 颗主题色点均可实时切换整套原型外观！",
      points: [
        ["单一事实来源色板", "预览卡与 8 颗主题色点直接绑定 kcThemePalettes，彻底杜绝「预览是 A 色、界面是 B 色」。"],
        ["AMOLED 零彩色保护", "在深色与 AMOLED 下清晰提示零彩色/稳态珊瑚规则，点击即可当场验证。"]
      ]
    },
    download_import: {
      badge: "对应 11_download_import.png",
      title: "下载与导入 — 打包配置卡 × 三合一导入矩阵",
      lead: "将旧版散落的 CBZ 开关、线程数滑块与三行导入按钮整合为两张高内聚分组卡，并增加当前离线缓存队列状态提示。",
      points: [
        ["下载参数与说明内聚成卡", "CBZ 打包开关、5 线程滑块与负载建议收纳于同一张分组卡，不再悬空散落。"],
        ["统一导入动作入口", "CBZ/ZIP 单包、文件夹批量压缩包、图片目录三类导入入口统一用右侧紧凑胶囊按钮对齐。"]
      ]
    },
    comic_sources: {
      badge: "对应 12_comic_sources.png",
      title: "漫画源管理 — 清晰源卡片 × 直接开关控制",
      lead: "优化旧版源卡片内「5 个小标签 + 3 个大灰按钮挤作一团」的局促感：右上角改用直观 KcSwitch 控制启用状态，能力标签与连通延迟分层排布。",
      points: [
        ["右上角开关取代歧义按钮", "启用/停用直接用右上角 KcSwitch 表达，底部只保留轻量「测试连通」与「检查更新」动作。"],
        ["能力与连通状态一目了然", "发现 2/2、分类 1/1 与绿色连通延迟点分列清晰，域名与版本号用等宽字体克制呈现。"]
      ]
    },
    detail: {
      badge: "对应 14_comic_detail.png",
      title: "漫画详情 — 封面氛围头图 × 全宽主 CTA × 四态章节",
      lead: "彻底重构旧版白底干放小封面、作者/更新时间做成刺眼大红胶囊（层级倒挂）的问题：主阅读按钮全宽置顶，元信息回归中性芯片，章节网格四态分明。",
      points: [
        ["解决元信息喧宾夺主", "作者与更新时间改用中性宣纸芯片（#F0ECE6），把唯一的品牌朱砂色 100% 留给「继续阅读」主按钮与当前在读章节。"],
        ["四态章节网格", "当前在读（朱砂描边+柔光底）、已读（浅灰降噪）、已下载（勾选标）与未读一眼可辨。"]
      ]
    },
    reader: {
      badge: "对应 15 / 16_reader.png",
      title: "沉浸阅读器 — 全屏画面 × 暗色磨砂浮岛 HUD",
      lead: "解决旧版 16_reader_menu.png 顶部与底部两块纯白不透明硬条把漫画硬生生切碎的问题：控制菜单化作暗色毛玻璃浮岛，轻触画面自由显隐。",
      points: [
        ["点击画面即可切换沉浸态 / 菜单态", "同时覆盖 15_reader（纯画面 + 右下微标）与 16_reader_menu（浮岛控制条）两张真机截图场景。"],
        ["单胶囊进度岛整合高频操作", "上一话/下一话、页码滑块与目录/亮度/模式/收藏/设置全部集成于底部暗色毛玻璃浮岛，不再割裂漫画构图。"]
      ]
    }
  };

  const params = new URLSearchParams(window.location.search);
  const state = {
    viewMode: params.get("view") || "interactive",
    theme: params.get("theme") || "light",
    screen: params.get("screen") || "explore",
    uiState: params.get("state") || "normal",
    accentId: "default",
    heroIndex: 0,
    selectedComicId: "fox",
    exploreSource: "51漫画",
    searchSource: "全部源",
    catRegion: "全部",
    catGenre: "奇幻",
    catProgress: "全部",
    favFolder: "全部",
    historyFilter: "全部",
    sourceFilter: "全部",
    isFavorited: true,
    synopsisExpanded: false,
    chapterAsc: true,
    readerHudOpen: true,
    readerPage: 14,
    settingAutoStrip: true,
    settingDoubleZoom: true,
    settingTapPage: true,
    settingVolPage: true,
    settingHideNav: true,
    settingCbzPack: true,
    src51Enabled: true,
    src18Enabled: true
  };

  let toastTimer = null;

  function getComic(id) {
    return COMICS.find((c) => c.id === id) || COMICS[0];
  }

  function hexToRgba(hex, alpha) {
    const clean = hex.replace("#", "");
    const r = parseInt(clean.substring(0, 2), 16);
    const g = parseInt(clean.substring(2, 4), 16);
    const b = parseInt(clean.substring(4, 6), 16);
    return `rgba(${r}, ${g}, ${b}, ${alpha})`;
  }

  function applyThemeAccent(el, theme) {
    el.setAttribute("data-theme", theme);
    if (theme === "light") {
      const preset = ACCENT_PRESETS.find((a) => a.id === state.accentId) || ACCENT_PRESETS[0];
      el.style.setProperty("--kc-accent", preset.color);
      el.style.setProperty("--kc-accent-tint", hexToRgba(preset.color, 0.10));
      el.style.setProperty("--kc-accent-border", hexToRgba(preset.color, 0.34));
      el.style.setProperty("--kc-hero-aura", hexToRgba(preset.color, 0.13));
    } else {
      el.style.removeProperty("--kc-accent");
      el.style.removeProperty("--kc-accent-tint");
      el.style.removeProperty("--kc-accent-border");
      el.style.removeProperty("--kc-hero-aura");
    }
  }

  function showToast(msg) {
    const t = document.getElementById("kc-live-toast");
    if (!t) return;
    t.textContent = msg;
    t.classList.add("show");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => t.classList.remove("show"), 2000);
  }

  function renderStatusBar(extraClass) {
    return `
      <div class="status-bar ${extraClass || ""}">
        <span>20:41</span>
        <div class="camera-punch"></div>
        <div class="status-icons">
          <svg width="15" height="11" viewBox="0 0 16 12" fill="currentColor"><rect x="0" y="7" width="2.6" height="5" rx="0.8"/><rect x="4.2" y="5" width="2.6" height="7" rx="0.8"/><rect x="8.4" y="2.6" width="2.6" height="9.4" rx="0.8"/><rect x="12.6" y="0" width="2.6" height="12" rx="0.8"/></svg>
          <svg width="15" height="11" viewBox="0 0 18 13" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><path d="M1.5 4.2a11 11 0 0 1 15 0"/><path d="M4.5 7.4a6.8 6.8 0 0 1 9 0"/><circle cx="9" cy="11" r="1.3" fill="currentColor" stroke="none"/></svg>
          <svg width="21" height="11" viewBox="0 0 24 12" fill="none"><rect x="1" y="1" width="19" height="10" rx="2.8" stroke="currentColor" stroke-width="1.5"/><rect x="3.2" y="3.2" width="13" height="5.6" rx="1.2" fill="currentColor"/><rect x="21.5" y="4" width="1.8" height="4" rx="0.8" fill="currentColor"/></svg>
        </div>
      </div>
    `;
  }

  function renderDock(activeScreen) {
    const tabs = [
      { id: "categories", label: "分类", icon: ICONS.grid },
      { id: "favorites", label: "收藏", icon: ICONS.heart },
      { id: "home", label: "主页", icon: ICONS.home },
      { id: "explore", label: "发现", icon: ICONS.compass },
      { id: "history", label: "历史", icon: ICONS.clock }
    ];
    return `
      <div class="kc-dock-wrap">
        <div class="kc-dock">
          ${tabs
            .map(
              (t) => `
            <button class="kc-dock-item ${activeScreen === t.id ? "active" : ""}" data-nav="${t.id}" aria-label="${t.label}">
              ${t.icon}
              <span>${t.label}</span>
            </button>`
            )
            .join("")}
        </div>
      </div>
    `;
  }

  function renderCoverCard(comic, opts) {
    const o = opts || {};
    const isErr = o.forceError;
    return `
      <div class="comic-card" data-open-comic="${comic.id}">
        <div class="comic-cover-box">
          ${
            isErr
              ? `<div class="cover-error-box">
                   <div class="cover-monogram">${comic.title[0]}</div>
                   <div class="cover-retry-pill">${ICONS.refresh} 点按重试</div>
                 </div>`
              : `<img src="${comic.cover}" alt="${comic.title}">
                 ${o.showUpdate && comic.updatedNew ? `<div class="cover-update-dot">更新</div>` : ""}
                 <div class="cover-scrim">
                   <span class="cover-ep">${comic.latest}</span>
                   ${comic.progress > 0 ? `<span class="cover-pct">${comic.progress}%</span>` : ""}
                 </div>
                 ${
                   comic.progress > 0
                     ? `<div class="cover-progress-track"><div class="cover-progress-bar" style="width:${comic.progress}%"></div></div>`
                     : ""
                 }`
          }
        </div>
        <div class="comic-title">${comic.title}</div>
        <div class="comic-sub">${comic.author} · ${comic.source}</div>
      </div>
    `;
  }

  function renderSkeletonGrid() {
    return `
      <div class="comic-grid">
        ${[0, 1, 2, 3]
          .map(
            () => `
          <div>
            <div class="skel" style="width:100%;aspect-ratio:3/4.1;border-radius:14px;"></div>
            <div class="skel" style="height:14px;width:86%;margin-top:9px;border-radius:6px;"></div>
            <div class="skel" style="height:11px;width:54%;margin-top:6px;border-radius:6px;"></div>
          </div>`
          )
          .join("")}
      </div>
    `;
  }

  function renderEmptyState(title, desc, btnLabel, targetScreen) {
    return `
      <div class="empty-state-box">
        <img class="empty-mascot" src="./assets/chibi_crawl.webp" alt="KongComic mascot">
        <div class="empty-title">${title}</div>
        <div class="empty-desc">${desc}</div>
        <div class="empty-actions">
          <button class="kc-btn-primary" data-nav="${targetScreen || "explore"}">${btnLabel}</button>
          <button class="kc-btn-tonal" data-toast="已打开新建收藏夹弹窗" style="height:36px;font-size:12.5px;">新建文件夹</button>
        </div>
      </div>
    `;
  }

  /* ── 01: Home ──────────────────────────────────────────────────────── */
  function renderScreenHome(uiState) {
    const hero = COMICS[state.heroIndex % COMICS.length];
    const leftComic = COMICS[(state.heroIndex + COMICS.length - 1) % COMICS.length];
    const rightComic = COMICS[(state.heroIndex + 1) % COMICS.length];

    let body = "";
    if (uiState === "empty") {
      body = `
        <div class="bento-grid" style="margin-top:4px;">
          <div class="bento-card" data-toast="暂无追更提醒"><div class="bento-left"><div class="bento-icon accent">${ICONS.refresh}</div><div><div class="bento-label">追更</div><div class="bento-sub">自动检查更新</div></div></div><span class="bento-badge">0</span></div>
          <div class="bento-card" data-nav="download_import"><div class="bento-left"><div class="bento-icon">${ICONS.folder}</div><div><div class="bento-label">本地</div><div class="bento-sub">CBZ / 文件夹</div></div></div><span class="bento-badge">0</span></div>
          <div class="bento-card" data-toast="图片收藏空"><div class="bento-left"><div class="bento-icon">${ICONS.image}</div><div><div class="bento-label">图片收藏</div><div class="bento-sub">精彩单页</div></div></div><span class="bento-badge">0</span></div>
          <div class="bento-card" data-nav="comic_sources"><div class="bento-left"><div class="bento-icon">${ICONS.globe}</div><div><div class="bento-label">漫画源</div><div class="bento-sub"><span class="status-dot"></span>已连通</div></div></div><span class="bento-badge">2</span></div>
        </div>
        ${renderEmptyState("开始你的第一部漫画", "从已启用的漫画源挑选喜欢的作品，阅读进度和追更提醒会自动汇集到这里。", "去发现页看看", "explore")}
      `;
    } else if (uiState === "loading") {
      body = `
        <div class="hero-stage">
          <div class="skel" style="width:162px;height:224px;border-radius:16px;margin-bottom:14px;"></div>
          <div class="skel" style="width:180px;height:18px;border-radius:8px;"></div>
          <div class="skel" style="width:120px;height:12px;border-radius:6px;margin-top:8px;"></div>
        </div>
        <div class="bento-grid">
          <div class="skel" style="height:64px;border-radius:16px;"></div>
          <div class="skel" style="height:64px;border-radius:16px;"></div>
          <div class="skel" style="height:64px;border-radius:16px;"></div>
          <div class="skel" style="height:64px;border-radius:16px;"></div>
        </div>
      `;
    } else {
      body = `
        <div class="hero-stage">
          <div class="hero-aura"></div>
          <div class="hero-stack">
            <div class="hero-card left" data-hero-shift="-1" title="切换上一部">
              <img src="${leftComic.cover}" alt="${leftComic.title}">
            </div>
            <div class="hero-card right" data-hero-shift="1" title="切换下一部">
              <img src="${rightComic.cover}" alt="${rightComic.title}">
            </div>
            <div class="hero-card center" data-open-comic="${hero.id}">
              <img src="${hero.cover}" alt="${hero.title}">
              <div class="hero-progress-strip">
                <div class="hero-progress-fill" style="width:${hero.progress}%"></div>
              </div>
            </div>
          </div>
          <div class="hero-meta">
            <div class="hero-title" data-open-comic="${hero.id}">${hero.title}</div>
            <div class="hero-sub">${hero.author} · 读至 ${hero.currentEp} (${hero.progress}%)</div>
            <div class="hero-actions">
              <button class="kc-btn-primary" data-open-reader="${hero.id}">${ICONS.play} 继续阅读</button>
              <button class="kc-btn-tonal" data-open-comic="${hero.id}">详情</button>
            </div>
          </div>
        </div>

        <div class="bento-grid">
          <div class="bento-card" data-nav="favorites">
            <div class="bento-left">
              <div class="bento-icon accent">${ICONS.refresh}</div>
              <div>
                <div class="bento-label">追更</div>
                <div class="bento-sub">今日新章</div>
              </div>
            </div>
            <span class="bento-badge hot">3</span>
          </div>
          <div class="bento-card" data-nav="download_import">
            <div class="bento-left">
              <div class="bento-icon">${ICONS.folder}</div>
              <div>
                <div class="bento-label">本地</div>
                <div class="bento-sub">CBZ / 缓存</div>
              </div>
            </div>
            <span class="bento-badge">12</span>
          </div>
          <div class="bento-card" data-toast="已收藏 28 张精彩分镜">
            <div class="bento-left">
              <div class="bento-icon">${ICONS.image}</div>
              <div>
                <div class="bento-label">图片收藏</div>
                <div class="bento-sub">精选单页</div>
              </div>
            </div>
            <span class="bento-badge">28</span>
          </div>
          <div class="bento-card" data-nav="comic_sources">
            <div class="bento-left">
              <div class="bento-icon">${ICONS.globe}</div>
              <div>
                <div class="bento-label">漫画源</div>
                <div class="bento-sub"><span class="status-dot"></span>2 个正常</div>
              </div>
            </div>
            <span class="bento-badge">2</span>
          </div>
        </div>

        <div class="kc-section-head">
          <span class="kc-section-title">最近在看</span>
          <button class="kc-section-more" data-nav="history">全部 ${ICONS.chevron}</button>
        </div>
        <div class="mini-shelf">
          ${COMICS.slice(0, 5)
            .map(
              (c) => `
            <div class="mini-book" data-open-comic="${c.id}">
              <div class="mini-cover">
                <img src="${c.cover}" alt="${c.title}">
                <div class="cover-progress-track"><div class="cover-progress-bar" style="width:${c.progress}%"></div></div>
              </div>
              <div class="mini-title">${c.title}</div>
              <div class="mini-meta">${c.latest}</div>
            </div>`
            )
            .join("")}
        </div>
      `;
    }

    return `
      ${renderStatusBar()}
      <div class="kc-topbar">
        <span class="kc-topbar-title">主页</span>
        <div class="kc-topbar-actions">
          <button class="kc-icon-btn" data-nav="search">${ICONS.search}</button>
          <button class="kc-icon-btn" data-nav="settings">${ICONS.settings}</button>
        </div>
      </div>
      <div class="app-scroll">${body}</div>
      ${renderDock("home")}
      <div class="gesture-pill"></div>
    `;
  }

  /* ── 02: Categories ────────────────────────────────────────────────── */
  function renderScreenCategories(uiState) {
    const regions = ["全部", "国产漫画", "日本漫画", "韩国漫画", "欧美漫画"];
    const genres = ["全部", "奇幻", "古风", "科幻", "机甲", "都市", "恋爱生活", "悬疑推理", "热血", "治愈日常"];
    const progresses = ["全部", "连载中", "已完结"];

    const matched = COMICS.filter((c) => {
      const rOk = state.catRegion === "全部" || c.region === state.catRegion;
      const gOk = state.catGenre === "全部" || c.tags.includes(state.catGenre);
      const pOk = state.catProgress === "全部" || c.status === state.catProgress;
      return rOk && gOk && pOk;
    });

    let content = "";
    if (uiState === "loading") {
      content = renderSkeletonGrid();
    } else if (uiState === "empty" || matched.length === 0) {
      content = renderEmptyState("该组合下暂无作品", "尝试放宽地区或题材筛选条件，或切换到其他漫画源。", "重置筛选", "categories");
    } else {
      content = `
        <div class="cat-result-bar">
          <span>匹配 <strong>${matched.length * 24}</strong> 部作品</span>
          <span>${state.catRegion} · ${state.catGenre}</span>
        </div>
        <div class="comic-grid">
          ${matched.map((c) => renderCoverCard(c, { forceError: uiState === "error" })).join("")}
        </div>
      `;
    }

    return `
      ${renderStatusBar()}
      <div class="kc-topbar">
        <span class="kc-topbar-title">分类</span>
        <div class="kc-topbar-actions">
          <button class="kc-icon-btn" data-nav="search">${ICONS.search}</button>
          <button class="kc-icon-btn" data-nav="settings">${ICONS.settings}</button>
        </div>
      </div>
      <div class="pill-row">
        <button class="kc-pill active">51漫画</button>
        <button class="kc-pill" data-toast="已切换至 18漫画 分类">18漫画</button>
        <button class="kc-pill dashed" data-nav="comic_sources">${ICONS.plus} 添加</button>
      </div>
      <div class="app-scroll">
        <div class="cat-group">
          <div class="cat-group-title"><span>地区</span><span>单选</span></div>
          <div class="cat-chips">
            ${regions
              .map(
                (r) =>
                  `<button class="cat-chip ${state.catRegion === r ? "active" : ""}" data-cat-region="${r}">${r}</button>`
              )
              .join("")}
          </div>
        </div>
        <div class="cat-group">
          <div class="cat-group-title"><span>题材</span><span>秩序中性色 · 告别 12 色噪音</span></div>
          <div class="cat-chips">
            ${genres
              .map(
                (g) =>
                  `<button class="cat-chip ${state.catGenre === g ? "active" : ""}" data-cat-genre="${g}">${g}</button>`
              )
              .join("")}
          </div>
        </div>
        <div class="cat-group">
          <div class="cat-group-title"><span>进度</span></div>
          <div class="cat-chips">
            ${progresses
              .map(
                (p) =>
                  `<button class="cat-chip ${state.catProgress === p ? "active" : ""}" data-cat-progress="${p}">${p}</button>`
              )
              .join("")}
          </div>
        </div>
        ${content}
      </div>
      ${renderDock("categories")}
      <div class="gesture-pill"></div>
    `;
  }

  /* ── 03: Favorites ─────────────────────────────────────────────────── */
  function renderScreenFavorites(uiState) {
    const folders = [
      { id: "全部", count: 6 },
      { id: "追更中", count: 4 },
      { id: "完结典藏", count: 2 }
    ];
    const items =
      state.favFolder === "追更中"
        ? COMICS.filter((c) => c.status === "连载中")
        : state.favFolder === "完结典藏"
        ? COMICS.filter((c) => c.status === "已完结")
        : COMICS;

    let body = "";
    if (uiState === "empty") {
      body = renderEmptyState("还没有收藏", "从任意漫画源收藏的漫画都会整齐收纳在这里，并自动追踪新话更新。", "去发现页看看", "explore");
    } else if (uiState === "loading") {
      body = renderSkeletonGrid();
    } else {
      body = `
        <div class="comic-grid">
          ${items
            .map((c, idx) =>
              renderCoverCard(c, {
                showUpdate: true,
                forceError: uiState === "error" && idx === 0
              })
            )
            .join("")}
        </div>
      `;
    }

    return `
      ${renderStatusBar()}
      <div class="kc-topbar">
        <span class="kc-topbar-title">收藏</span>
        <div class="kc-topbar-actions">
          <button class="kc-icon-btn" data-toast="管理收藏夹与排序">${ICONS.folder}</button>
          <button class="kc-icon-btn" data-nav="search">${ICONS.search}</button>
        </div>
      </div>
      <div class="pill-row">
        ${folders
          .map(
            (f) =>
              `<button class="kc-pill ${state.favFolder === f.id ? "active" : ""}" data-fav-folder="${f.id}">${f.id} · ${f.count}</button>`
          )
          .join("")}
        <button class="kc-pill dashed" data-toast="新建收藏文件夹">${ICONS.plus} 新建</button>
      </div>
      <div class="app-scroll">${body}</div>
      ${renderDock("favorites")}
      <div class="gesture-pill"></div>
    `;
  }

  /* ── 04: Explore ───────────────────────────────────────────────────── */
  function renderScreenExplore(uiState) {
    const sources = ["51漫画", "最近更新", "18漫画"];
    const spotlight = COMICS[0];

    let body = "";
    if (uiState === "loading") {
      body = `
        <div style="padding:4px 18px 14px;"><div class="skel" style="height:136px;border-radius:18px;"></div></div>
        ${renderSkeletonGrid()}
      `;
    } else if (uiState === "empty") {
      body = renderEmptyState("当前漫画源暂无内容", "切换其他漫画源或前往源仓库添加更多书源。", "管理漫画源", "comic_sources");
    } else {
      body = `
        <div class="spotlight-card" data-open-comic="${spotlight.id}">
          <div class="spotlight-cover">
            <img src="${spotlight.cover}" alt="${spotlight.title}">
          </div>
          <div class="spotlight-body">
            <div class="spotlight-kicker">今日精选 · 国漫热榜</div>
            <div class="spotlight-title">${spotlight.title}</div>
            <div class="spotlight-desc">${spotlight.desc}</div>
            <div class="spotlight-foot">
              <span>${spotlight.author} · ${spotlight.latest}</span>
              <span class="spotlight-go">立即阅读 ›</span>
            </div>
          </div>
        </div>

        <div class="kc-section-head">
          <span class="kc-section-title">国产漫画</span>
          <button class="kc-section-more" data-nav="categories">查看更多 ${ICONS.chevron}</button>
        </div>

        <div class="comic-grid">
          ${COMICS.map((c, idx) =>
            renderCoverCard(c, {
              forceError: uiState === "error" && (idx === 1 || idx === 3)
            })
          ).join("")}
        </div>
      `;
    }

    return `
      ${renderStatusBar()}
      <div class="kc-topbar">
        <span class="kc-topbar-title">发现</span>
        <div class="kc-topbar-actions">
          <button class="kc-icon-btn" data-toast="已切换网格密度">${ICONS.grid}</button>
          <button class="kc-icon-btn" data-nav="search">${ICONS.search}</button>
          <button class="kc-icon-btn" data-nav="settings">${ICONS.settings}</button>
        </div>
      </div>
      <div class="pill-row">
        ${sources
          .map(
            (s) =>
              `<button class="kc-pill ${state.exploreSource === s ? "active" : ""}" data-source="${s}">${s}</button>`
          )
          .join("")}
        <button class="kc-pill dashed" data-nav="comic_sources">${ICONS.plus} 添加</button>
      </div>
      <div class="app-scroll">${body}</div>
      ${renderDock("explore")}
      <div class="gesture-pill"></div>
    `;
  }

  /* ── 05: History ───────────────────────────────────────────────────── */
  function renderScreenHistory(uiState) {
    const filters = ["全部", "今天", "近7天", "近30天", "更早"];
    const topComic = COMICS[0];

    let body = "";
    if (uiState === "empty") {
      body = renderEmptyState("暂无阅读记录", "你读过的每一部漫画与精确页码都会保留在这里，随时无缝续看。", "去发现页看看", "explore");
    } else if (uiState === "loading") {
      body = `
        <div style="padding:4px 18px 14px;"><div class="skel" style="height:118px;border-radius:18px;"></div></div>
        <div style="padding:0 18px;display:flex;flex-direction:column;gap:10px;">
          <div class="skel" style="height:76px;border-radius:14px;"></div>
          <div class="skel" style="height:76px;border-radius:14px;"></div>
        </div>
      `;
    } else {
      body = `
        <div class="resume-card">
          <div class="resume-thumb"><img src="${topComic.cover}" alt="${topComic.title}"></div>
          <div class="resume-body">
            <div class="resume-kicker">上次阅读 · 刚刚</div>
            <div class="resume-title">${topComic.title}</div>
            <div class="resume-meta">${topComic.currentEp} · ${topComic.progress}%</div>
            <div class="resume-bar"><div class="resume-bar-fill" style="width:${topComic.progress}%"></div></div>
            <button class="kc-btn-primary" style="height:32px;padding:0 14px;font-size:12px;" data-open-reader="${topComic.id}">${ICONS.play} 继续阅读</button>
          </div>
        </div>

        <div class="pill-row">
          ${filters
            .map(
              (f) =>
                `<button class="kc-pill ${state.historyFilter === f ? "active" : ""}" data-hist-filter="${f}">${f}</button>`
            )
            .join("")}
        </div>

        <div class="settings-group-label" style="padding-top:4px;">今天 · 3 部</div>
        <div class="history-list">
          ${COMICS.slice(0, 3)
            .map(
              (c, i) => `
            <div class="history-row" data-open-comic="${c.id}">
              <div class="history-mini-cover"><img src="${c.cover}" alt="${c.title}"></div>
              <div style="flex:1;min-width:0;">
                <div class="settings-row-title" style="white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${c.title}</div>
                <div class="settings-row-sub">${c.currentEp} · 已读 ${c.progress}%</div>
                <div class="settings-row-sub" style="font-size:11px;opacity:0.75;">${c.source} · ${i === 0 ? "20:38" : i === 1 ? "18:12" : "13:05"}</div>
              </div>
              <span style="color:var(--kc-ink-3)">${ICONS.chevron}</span>
            </div>`
            )
            .join("")}
        </div>

        <div class="settings-group-label">近 7 天 · 3 部</div>
        <div class="history-list">
          ${COMICS.slice(3, 6)
            .map(
              (c) => `
            <div class="history-row" data-open-comic="${c.id}">
              <div class="history-mini-cover"><img src="${c.cover}" alt="${c.title}"></div>
              <div style="flex:1;min-width:0;">
                <div class="settings-row-title" style="white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${c.title}</div>
                <div class="settings-row-sub">${c.currentEp} · 已读 ${c.progress}%</div>
                <div class="settings-row-sub" style="font-size:11px;opacity:0.75;">${c.source} · ${c.updated}</div>
              </div>
              <span style="color:var(--kc-ink-3)">${ICONS.chevron}</span>
            </div>`
            )
            .join("")}
        </div>
      `;
    }

    return `
      ${renderStatusBar()}
      <div class="kc-topbar">
        <span class="kc-topbar-title">历史</span>
        <div class="kc-topbar-actions">
          <button class="kc-icon-btn" data-nav="search">${ICONS.search}</button>
        </div>
      </div>
      <div class="app-scroll">${body}</div>
      ${renderDock("history")}
      <div class="gesture-pill"></div>
    `;
  }

  /* ── 06: Search (对应 06_search.png 布局优化) ──────────────────────── */
  function renderScreenSearch() {
    const searchSources = ["全部源", "51漫画", "18漫画"];
    const recents = ["青丘女帝", "天绘神画", "星渊机甲", "龙女回归", "森先生"];
    return `
      ${renderStatusBar()}
      <div class="kc-topbar">
        <div style="display:flex;align-items:center;gap:4px;">
          <button class="kc-icon-btn" data-nav="explore">${ICONS.back}</button>
          <span class="kc-topbar-title" style="font-size:20px;">搜索</span>
        </div>
        <button class="kc-icon-btn" data-nav="comic_sources">${ICONS.settings}</button>
      </div>
      <div class="search-box-wrap">
        <div class="kc-search-input">
          ${ICONS.search}
          <input type="text" placeholder="搜索漫画名、作者或粘贴作品直链…" readonly value="" />
        </div>
      </div>
      <div class="pill-row">
        ${searchSources
          .map(
            (s) =>
              `<button class="kc-pill ${state.searchSource === s ? "active" : ""}" data-search-src="${s}">${s}</button>`
          )
          .join("")}
      </div>
      <div class="app-scroll no-dock">
        <div class="settings-group-label" style="padding-top:4px;">快捷检索</div>
        <div class="settings-card">
          <div class="settings-row" data-nav="favorites">
            <div class="settings-icon-box accent">${ICONS.book}</div>
            <div class="settings-row-text">
              <div class="settings-row-title">搜索本地收藏与历史</div>
              <div class="settings-row-sub">支持无网离线秒搜已存书架</div>
            </div>
            <span style="color:var(--kc-ink-3)">${ICONS.chevron}</span>
          </div>
        </div>

        <div class="settings-group-label">最近搜索</div>
        <div class="cat-group" style="margin-bottom:8px;">
          <div class="search-tag-cloud">
            ${recents
              .map(
                (r) =>
                  `<button class="cat-chip" data-open-comic="fox">${r}</button>`
              )
              .join("")}
          </div>
        </div>

        <div class="settings-group-label">热门追更作品</div>
        <div class="history-list">
          ${COMICS.slice(0, 4)
            .map(
              (c, idx) => `
            <div class="history-row" data-open-comic="${c.id}">
              <span style="width:20px;font-size:13px;font-weight:800;color:${idx < 2 ? "var(--kc-accent)" : "var(--kc-ink-3)"};font-variant-numeric:tabular-nums;">0${idx + 1}</span>
              <div class="history-mini-cover" style="width:40px;height:54px;"><img src="${c.cover}" alt="${c.title}"></div>
              <div style="flex:1;min-width:0;">
                <div class="settings-row-title" style="white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${c.title}</div>
                <div class="settings-row-sub">${c.author} · ${c.latest}</div>
              </div>
              <span class="settings-value-pill">${c.source}</span>
            </div>`
            )
            .join("")}
        </div>
      </div>
      <div class="gesture-pill"></div>
    `;
  }

  /* ── 07: Settings Overview (对应 07_settings.png) ─────────────────── */
  function renderScreenSettings(themeForThisPhone) {
    const themeLabelMap = { light: "暖宣纸", dark: "暗影厅", amoled: "AMOLED 零彩" };
    const activeTheme = themeForThisPhone || state.theme;

    return `
      ${renderStatusBar()}
      <div class="kc-topbar">
        <div style="display:flex;align-items:center;gap:4px;">
          <button class="kc-icon-btn" data-nav="home">${ICONS.back}</button>
          <span class="kc-topbar-title" style="font-size:20px;">设置</span>
        </div>
        <button class="kc-icon-btn" data-nav="search">${ICONS.search}</button>
      </div>
      <div class="app-scroll no-dock">
        <div class="settings-group-label">阅读与显示</div>
        <div class="settings-card">
          <div class="settings-row" data-nav="reading_settings">
            <div class="settings-icon-box">${ICONS.book}</div>
            <div class="settings-row-text">
              <div class="settings-row-title">阅读与图片</div>
              <div class="settings-row-sub">阅读模式、条漫自适应、图片缩放</div>
            </div>
            <span style="color:var(--kc-ink-3)">${ICONS.chevron}</span>
          </div>
          <div class="settings-row" data-nav="reading_settings">
            <div class="settings-icon-box">${ICONS.sliders}</div>
            <div class="settings-row-text">
              <div class="settings-row-title">翻页与界面</div>
              <div class="settings-row-sub">点击翻页、音量键、沉浸状态栏</div>
            </div>
            <span style="color:var(--kc-ink-3)">${ICONS.chevron}</span>
          </div>
          <div class="settings-row" data-nav="appearance">
            <div class="settings-icon-box accent">${ICONS.palette}</div>
            <div class="settings-row-text">
              <div class="settings-row-title">外观</div>
              <div class="settings-row-sub">主题模式、主题强调色</div>
            </div>
            <span class="settings-value-pill">${themeLabelMap[activeTheme]}</span>
            <span style="color:var(--kc-ink-3)">${ICONS.chevron}</span>
          </div>
          <div class="settings-row" data-nav="explore">
            <div class="settings-icon-box">${ICONS.compass}</div>
            <div class="settings-row-text">
              <div class="settings-row-title">发现</div>
              <div class="settings-row-sub">漫画展示密度、搜索源、默认首页</div>
            </div>
            <span style="color:var(--kc-ink-3)">${ICONS.chevron}</span>
          </div>
        </div>

        <div class="settings-group-label">数据与网络</div>
        <div class="settings-card">
          <div class="settings-row" data-nav="favorites">
            <div class="settings-icon-box">${ICONS.folder}</div>
            <div class="settings-row-text">
              <div class="settings-row-title">收藏管理</div>
              <div class="settings-row-sub">本地收藏夹与追更策略</div>
            </div>
            <span style="color:var(--kc-ink-3)">${ICONS.chevron}</span>
          </div>
          <div class="settings-row" data-nav="comic_sources">
            <div class="settings-icon-box">${ICONS.globe}</div>
            <div class="settings-row-text">
              <div class="settings-row-title">漫画源与网络</div>
              <div class="settings-row-sub">已启用 2 个源 · 代理与 DNS</div>
            </div>
            <span style="color:var(--kc-ink-3)">${ICONS.chevron}</span>
          </div>
          <div class="settings-row" data-nav="download_import">
            <div class="settings-icon-box">${ICONS.download}</div>
            <div class="settings-row-text">
              <div class="settings-row-title">下载与导入</div>
              <div class="settings-row-sub">下载任务、CBZ 打包、本地导入</div>
            </div>
            <span style="color:var(--kc-ink-3)">${ICONS.chevron}</span>
          </div>
          <div class="settings-row" data-toast="WebDAV 增量同步已配置">
            <div class="settings-icon-box">${ICONS.cloud}</div>
            <div class="settings-row-text">
              <div class="settings-row-title">数据与备份</div>
              <div class="settings-row-sub">WebDAV 跨端同步、账号</div>
            </div>
            <span style="color:var(--kc-ink-3)">${ICONS.chevron}</span>
          </div>
        </div>

        <div class="settings-group-label">应用与权限</div>
        <div class="settings-card">
          <div class="settings-row" data-toast="缓存占用 128 MB · 运行流畅">
            <div class="settings-icon-box">${ICONS.shield}</div>
            <div class="settings-row-text">
              <div class="settings-row-title">应用、存储与权限</div>
              <div class="settings-row-sub">语言、缓存清理、后台运行权限</div>
            </div>
            <span style="color:var(--kc-ink-3)">${ICONS.chevron}</span>
          </div>
        </div>
      </div>
      <div class="gesture-pill"></div>
    `;
  }

  /* ── 08: Reading & Page UI Settings (对应 08 & 09 布局优化) ────────── */
  function renderScreenReadingSettings() {
    return `
      ${renderStatusBar()}
      <div class="kc-topbar">
        <div style="display:flex;align-items:center;gap:4px;">
          <button class="kc-icon-btn" data-nav="settings">${ICONS.back}</button>
          <span class="kc-topbar-title" style="font-size:20px;">阅读与翻页</span>
        </div>
      </div>
      <div class="app-scroll no-dock">
        <div class="settings-group-label">阅读布局</div>
        <div class="settings-card">
          <div class="settings-row" data-toast="切换阅读模式：连续 / 单页 / 双页">
            <div class="settings-row-text">
              <div class="settings-row-title">阅读模式</div>
            </div>
            <span class="kc-value-chip">连续 (从上到下) ▾</span>
          </div>
          <div class="settings-row" data-toggle-switch="autoStrip">
            <div class="settings-row-text">
              <div class="settings-row-title">自动识别条漫</div>
              <div class="settings-row-sub">长图条漫自动启用无缝纵滑</div>
            </div>
            <div class="kc-switch ${state.settingAutoStrip ? "on" : ""}"></div>
          </div>
          <div class="settings-row" data-toast="图片适配模式：适配宽度">
            <div class="settings-row-text">
              <div class="settings-row-title">图片适配模式</div>
            </div>
            <span class="kc-value-chip">适配宽度 ▾</span>
          </div>
        </div>

        <div class="settings-group-label">图片缩放与预加载（内缩滑块防贴边）</div>
        <div class="settings-card">
          <div class="settings-row" data-toggle-switch="doubleZoom">
            <div class="settings-row-text">
              <div class="settings-row-title">双击与长按缩放</div>
              <div class="settings-row-sub">按压位置局部放大分镜细节</div>
            </div>
            <div class="kc-switch ${state.settingDoubleZoom ? "on" : ""}"></div>
          </div>
          <div class="settings-slider-row">
            <div class="slider-head">
              <span class="settings-row-title">显示宽度百分比</span>
              <span class="kc-value-chip">100%</span>
            </div>
            <div class="kc-slider-track">
              <div class="kc-slider-fill" style="width:100%"><div class="kc-slider-thumb"></div></div>
            </div>
          </div>
          <div class="settings-slider-row">
            <div class="slider-head">
              <span class="settings-row-title">预加载图片页数</span>
              <span class="kc-value-chip">4 页</span>
            </div>
            <div class="kc-slider-track">
              <div class="kc-slider-fill" style="width:45%"><div class="kc-slider-thumb"></div></div>
            </div>
          </div>
        </div>

        <div class="settings-group-label">翻页与沉浸界面</div>
        <div class="settings-card">
          <div class="settings-row" data-toggle-switch="tapPage">
            <div class="settings-row-text">
              <div class="settings-row-title">点击区域翻页</div>
              <div class="settings-row-sub">边缘 30% 翻页，中央唤出浮岛菜单</div>
            </div>
            <div class="kc-switch ${state.settingTapPage ? "on" : ""}"></div>
          </div>
          <div class="settings-row" data-toggle-switch="volPage">
            <div class="settings-row-text">
              <div class="settings-row-title">使用音量键翻页</div>
            </div>
            <div class="kc-switch ${state.settingVolPage ? "on" : ""}"></div>
          </div>
          <div class="settings-row" data-toggle-switch="hideNav">
            <div class="settings-row-text">
              <div class="settings-row-title">阅读时隐藏系统导航栏</div>
              <div class="settings-row-sub">画面铺满整屏，仅保留右下角微标</div>
            </div>
            <div class="kc-switch ${state.settingHideNav ? "on" : ""}"></div>
          </div>
        </div>
      </div>
      <div class="gesture-pill"></div>
    `;
  }

  /* ── 09: Appearance (对应 10_appearance.png) ──────────────────────── */
  function renderScreenAppearance(themeForThisPhone) {
    const activeTheme = themeForThisPhone || state.theme;
    return `
      ${renderStatusBar()}
      <div class="kc-topbar">
        <div style="display:flex;align-items:center;gap:4px;">
          <button class="kc-icon-btn" data-nav="settings">${ICONS.back}</button>
          <span class="kc-topbar-title" style="font-size:20px;">外观</span>
        </div>
      </div>
      <div class="app-scroll no-dock">
        <div class="settings-group-label">主题模式（点击卡片实时切换全站）</div>
        <div class="theme-cards-grid">
          <div class="theme-preview-card ${activeTheme === "light" ? "active" : ""}" data-set-theme="light">
            <div class="mini-ui-mock m-light">
              <div class="mock-bars">
                <div class="mock-bar" style="width:62%;background:#171413;opacity:0.7;"></div>
                <div class="mock-bar" style="width:88%;background:#171413;opacity:0.16;"></div>
              </div>
              <div class="mock-accent" style="background:#D4381B;"></div>
            </div>
            <div class="theme-card-name">浅色宣纸</div>
            <div class="theme-card-sub">#F8F6F3</div>
          </div>
          <div class="theme-preview-card ${activeTheme === "dark" ? "active" : ""}" data-set-theme="dark">
            <div class="mini-ui-mock m-dark">
              <div class="mock-bars">
                <div class="mock-bar" style="width:62%;background:#F0ECEE;opacity:0.75;"></div>
                <div class="mock-bar" style="width:88%;background:#F0ECEE;opacity:0.18;"></div>
              </div>
              <div class="mock-accent" style="background:#E85A3F;"></div>
            </div>
            <div class="theme-card-name">深色暗影</div>
            <div class="theme-card-sub">#100D0F</div>
          </div>
          <div class="theme-preview-card ${activeTheme === "amoled" ? "active" : ""}" data-set-theme="amoled">
            <div class="mini-ui-mock m-amoled">
              <div class="mock-bars">
                <div class="mock-bar" style="width:62%;background:#F2F2F2;opacity:0.8;"></div>
                <div class="mock-bar" style="width:88%;background:#F2F2F2;opacity:0.2;"></div>
              </div>
              <div class="mock-accent" style="background:#F2F2F2;"></div>
            </div>
            <div class="theme-card-name">AMOLED</div>
            <div class="theme-card-sub">纯黑零彩</div>
          </div>
        </div>

        <div class="settings-group-label">主题颜色（kcThemePalettes）</div>
        <div class="settings-card">
          <div class="swatch-grid">
            ${ACCENT_PRESETS.map(
              (a) => `
              <button class="swatch-item ${state.accentId === a.id ? "active" : ""}" data-set-accent="${a.id}">
                <div class="swatch-circle" style="background:${a.color};">
                  ${state.accentId === a.id ? ICONS.check : ""}
                </div>
                <span class="swatch-name">${a.name}</span>
              </button>`
            ).join("")}
          </div>
        </div>
        <p style="font-size:11.5px;line-height:1.58;color:var(--kc-ink-3);padding:10px 22px;">
          仅作用于浅色外观：深色外观统一用高对比品牌暖珊瑚（#E85A3F），AMOLED 外观严格保持纯灰阶零彩色。
        </p>
      </div>
      <div class="gesture-pill"></div>
    `;
  }

  /* ── 10: Download & Import (对应 11_download_import.png 布局优化) ──── */
  function renderScreenDownloadImport() {
    return `
      ${renderStatusBar()}
      <div class="kc-topbar">
        <div style="display:flex;align-items:center;gap:4px;">
          <button class="kc-icon-btn" data-nav="settings">${ICONS.back}</button>
          <span class="kc-topbar-title" style="font-size:20px;">下载与导入</span>
        </div>
      </div>
      <div class="app-scroll no-dock">
        <div class="settings-group-label">下载配置</div>
        <div class="settings-card">
          <div class="settings-row" data-toggle-switch="cbzPack">
            <div class="settings-icon-box accent">${ICONS.download}</div>
            <div class="settings-row-text">
              <div class="settings-row-title">下载后自动打包为 CBZ</div>
              <div class="settings-row-sub">每个章节完成后封装为独立 .cbz 归档</div>
            </div>
            <div class="kc-switch ${state.settingCbzPack ? "on" : ""}"></div>
          </div>
          <div class="settings-slider-row">
            <div class="slider-head">
              <div>
                <div class="settings-row-title">并发下载线程数</div>
                <div class="settings-row-sub">推荐 3–8 线程，兼顾速度与内存占用</div>
              </div>
              <span class="kc-value-chip">5 线程</span>
            </div>
            <div class="kc-slider-track">
              <div class="kc-slider-fill" style="width:42%"><div class="kc-slider-thumb"></div></div>
            </div>
          </div>
        </div>

        <div class="settings-group-label">本地漫画导入</div>
        <div class="settings-card">
          <div class="settings-row" data-toast="选择本地 CBZ / ZIP / 7Z 文件">
            <div class="settings-icon-box">${ICONS.folder}</div>
            <div class="settings-row-text">
              <div class="settings-row-title">导入 CBZ / ZIP / 7Z</div>
              <div class="settings-row-sub">单本漫画压缩包直接导入书架</div>
            </div>
            <span class="kc-value-chip">导入</span>
          </div>
          <div class="settings-row" data-toast="扫描目录批量导入压缩包">
            <div class="settings-icon-box">${ICONS.layers}</div>
            <div class="settings-row-text">
              <div class="settings-row-title">从文件夹批量导入压缩包</div>
              <div class="settings-row-sub">自动识别目录下全部 .cbz / .zip / .7z</div>
            </div>
            <span class="kc-value-chip">批量导入</span>
          </div>
          <div class="settings-row" data-toast="选择包含图片的文件夹">
            <div class="settings-icon-box">${ICONS.image}</div>
            <div class="settings-row-text">
              <div class="settings-row-title">导入图片文件夹</div>
              <div class="settings-row-sub">将包含章节图片的目录作为漫画导入</div>
            </div>
            <span class="kc-value-chip">导入</span>
          </div>
        </div>
      </div>
      <div class="gesture-pill"></div>
    `;
  }

  /* ── 11: Comic Sources (对应 12_comic_sources.png 布局优化) ────────── */
  function renderScreenComicSources() {
    const filters = ["全部 2", "已启用 2", "有更新 0"];
    return `
      ${renderStatusBar()}
      <div class="kc-topbar">
        <div style="display:flex;align-items:center;gap:4px;">
          <button class="kc-icon-btn" data-nav="settings">${ICONS.back}</button>
          <span class="kc-topbar-title" style="font-size:20px;">漫画源</span>
        </div>
        <div class="kc-topbar-actions">
          <button class="kc-pill tonal" style="height:32px;font-size:12px;" data-toast="全部漫画源已是最新">${ICONS.refresh} 更新全部</button>
        </div>
      </div>
      <div class="app-scroll no-dock">
        <div class="source-add-card">
          <div style="font-size:13.5px;font-weight:700;color:var(--kc-ink);display:flex;align-items:center;gap:6px;">
            ${ICONS.plus} 添加漫画源
          </div>
          <div class="kc-search-input" style="height:42px;">
            ${ICONS.link}
            <input type="text" placeholder="输入漫画源 JS 配置 URL…" readonly />
          </div>
          <div class="source-btn-trio">
            <button class="kc-pill active" style="justify-content:center;" data-toast="打开官方源仓库">源仓库</button>
            <button class="kc-pill tonal" style="justify-content:center;" data-toast="从本地导入配置文件">导入文件</button>
            <button class="kc-pill tonal" style="justify-content:center;" data-toast="查看漫画源编写文档">帮助</button>
          </div>
        </div>

        <div class="pill-row">
          ${filters
            .map(
              (f, i) =>
                `<button class="kc-pill ${i === 0 ? "active" : ""}" data-toast="筛选：${f}">${f}</button>`
            )
            .join("")}
        </div>

        <div class="source-item-card">
          <div class="source-item-top">
            <div>
              <div class="source-item-title">
                <span>51漫画</span>
                <span class="source-ver">v1.2.0</span>
              </div>
              <div class="source-domain">cdn.jsdelivr.net</div>
            </div>
            <div class="kc-switch ${state.src51Enabled ? "on" : ""}" data-toggle-switch="src51"></div>
          </div>
          <div class="source-caps-row">
            <span class="source-cap-chip accent">发现 2/2</span>
            <span class="source-cap-chip accent">分类 1/1</span>
            <span class="source-cap-chip">搜索支持</span>
          </div>
          <div class="source-foot-bar">
            <span class="source-ping"><span class="status-dot"></span>连通正常 · 128 ms</span>
            <div class="source-mini-btns">
              <button class="source-mini-btn" data-toast="51漫画 延迟 128ms">${ICONS.link} 测试</button>
              <button class="source-mini-btn" data-toast="51漫画 已是最新版本">${ICONS.refresh} 更新</button>
            </div>
          </div>
        </div>

        <div class="source-item-card">
          <div class="source-item-top">
            <div>
              <div class="source-item-title">
                <span>18漫画</span>
                <span class="source-ver">v1.0.0</span>
              </div>
              <div class="source-domain">cdn.jsdelivr.net</div>
            </div>
            <div class="kc-switch ${state.src18Enabled ? "on" : ""}" data-toggle-switch="src18"></div>
          </div>
          <div class="source-caps-row">
            <span class="source-cap-chip accent">发现 1/1</span>
            <span class="source-cap-chip accent">分类 1/1</span>
            <span class="source-cap-chip">搜索支持</span>
          </div>
          <div class="source-foot-bar">
            <span class="source-ping"><span class="status-dot"></span>连通正常 · 164 ms</span>
            <div class="source-mini-btns">
              <button class="source-mini-btn" data-toast="18漫画 延迟 164ms">${ICONS.link} 测试</button>
              <button class="source-mini-btn" data-toast="18漫画 已是最新版本">${ICONS.refresh} 更新</button>
            </div>
          </div>
        </div>
      </div>
      <div class="gesture-pill"></div>
    `;
  }

  /* ── 12: Comic Detail (对应 14_comic_detail.png) ──────────────────── */
  function renderScreenDetail(uiState) {
    const comic = getComic(state.selectedComicId);
    const chapters = state.chapterAsc ? CHAPTERS : [...CHAPTERS].reverse();

    return `
      ${renderStatusBar("detail-overlay")}
      <div class="app-scroll no-dock">
        <div class="detail-hero-wrap">
          <div class="detail-ambient" style="background-image:url('${comic.cover}')"></div>
          <div class="detail-ambient-fade"></div>

          <div class="detail-topbar">
            <button class="kc-icon-btn" data-nav="explore" aria-label="返回">${ICONS.back}</button>
            <div class="kc-topbar-actions">
              <button class="kc-icon-btn" data-toast="已打开聚合换源">${ICONS.layers}</button>
              <button class="kc-icon-btn" data-toast="查看大图封面">${ICONS.image}</button>
            </div>
          </div>

          <div class="detail-header-row">
            <div class="detail-cover">
              ${
                uiState === "error"
                  ? `<div class="cover-error-box"><div class="cover-monogram">${comic.title[0]}</div><div class="cover-retry-pill">重试</div></div>`
                  : `<img src="${comic.cover}" alt="${comic.title}">`
              }
            </div>
            <div class="detail-info">
              <div class="detail-title">${comic.title}</div>
              <div class="detail-author">${comic.author}</div>
              <div class="detail-meta-line">
                <span class="detail-badge">${comic.status}</span>
                <span class="detail-badge">${comic.source}</span>
                <span class="detail-badge">${comic.latest}</span>
              </div>
            </div>
          </div>

          <div class="detail-cta-block">
            <button class="detail-primary-cta" data-open-reader="${comic.id}">
              ${ICONS.play}
              <span>继续阅读 · ${comic.currentEp} (${comic.progress}%)</span>
              <div class="cta-progress-bg"><div class="cta-progress-fill" style="width:${Math.max(12, comic.progress)}%"></div></div>
            </button>
            <div class="detail-action-row">
              <button class="detail-action-btn ${state.isFavorited ? "fav-on" : ""}" data-toggle-fav="1">
                ${state.isFavorited ? ICONS.heartFill : ICONS.heart}
                <span>${state.isFavorited ? "已收藏" : "收藏"}</span>
              </button>
              <button class="detail-action-btn" data-nav="download_import">
                ${ICONS.download}
                <span>下载</span>
              </button>
              <button class="detail-action-btn" data-toast="已复制漫画分享链接">
                ${ICONS.share}
                <span>分享</span>
              </button>
            </div>
          </div>
        </div>

        <div class="detail-card-section">
          <div class="detail-synopsis ${state.synopsisExpanded ? "" : "clamped"}">${comic.desc}</div>
          <button class="expand-link" data-toggle-synopsis="1">${state.synopsisExpanded ? "收起简介" : "展开全部"}</button>
          <div class="meta-kv-row">
            <span class="meta-neutral-chip">作者 <strong>${comic.author}</strong></span>
            <span class="meta-neutral-chip">更新 <strong>${comic.updated}</strong></span>
            ${comic.tags.map((t) => `<span class="meta-neutral-chip"># ${t}</span>`).join("")}
          </div>
        </div>

        <div class="detail-card-section">
          <div class="chapter-toolbar">
            <span class="kc-section-title" style="font-size:15.5px;">章节 (124)</span>
            <button class="kc-pill tonal" style="height:30px;font-size:12px;" data-toggle-sort="1">
              ${ICONS.sort} ${state.chapterAsc ? "升序" : "降序"}
            </button>
          </div>
          <div class="chapter-grid">
            ${chapters
              .map(
                (ch) => `
              <button class="chapter-item ${ch.state}" data-open-reader="${comic.id}">
                <span>${ch.label}</span>
                ${ch.state === "current" ? ICONS.play : ch.state === "downloaded" ? ICONS.check : ""}
              </button>`
              )
              .join("")}
          </div>
        </div>
      </div>
      <div class="gesture-pill"></div>
    `;
  }

  /* ── 13: Immersive Reader (对应 15 & 16_reader.png) ───────────────── */
  function renderScreenReader() {
    const comic = getComic(state.selectedComicId);
    const hudClass = state.readerHudOpen ? "hud-open" : "";
    return `
      <div class="reader-screen ${hudClass}" data-toggle-hud="1">
        ${renderStatusBar("overlay")}

        <div class="reader-strip">
          <div class="manga-panel p1">
            <img src="./assets/cover_fox.jpg" alt="Panel 1">
            <div class="panel-caption" style="top:106px;left:16px;">青丘月夜，红枫初落。</div>
          </div>
          <div class="manga-panel p2">
            <img src="./assets/cover_fox.jpg" alt="Panel 2">
            <div class="panel-caption" style="bottom:16px;right:16px;">「三世之约，今日也该清算了。」</div>
          </div>
          <div class="manga-panel p3">
            <img src="./assets/cover_abyss.jpg" alt="Panel 3">
            <div class="panel-caption" style="top:18px;left:16px;">与此同时，黑曜碎月之下——</div>
          </div>
        </div>

        <div class="reader-hint-pill">轻触画面唤出浮岛控制条</div>
        <div class="reader-micro-status">${comic.currentEp} · ${state.readerPage}/69 · 20:42</div>

        <div class="reader-hud-top" data-stop-hud="1">
          <button class="kc-icon-btn" style="color:#fff;" data-nav="detail" aria-label="返回">${ICONS.back}</button>
          <div class="reader-hud-title">
            <h4>${comic.title}</h4>
            <p>${comic.currentEp} · 条漫连续模式</p>
          </div>
          <button class="kc-icon-btn" style="color:#fff;" data-toast="已收藏本页分镜">${ICONS.image}</button>
          <button class="kc-icon-btn" style="color:#fff;" data-nav="reading_settings">${ICONS.settings}</button>
        </div>

        <div class="reader-hud-bottom" data-stop-hud="1">
          <div class="scrubber-row">
            <button class="hud-circle-btn" data-toast="已是上一话">${ICONS.prev}</button>
            <div class="scrubber-mid">
              <div class="scrubber-label">
                <span>${comic.currentEp}</span>
                <span id="reader-page-label">${state.readerPage} / 69</span>
              </div>
              <input class="kc-range" type="range" min="1" max="69" value="${state.readerPage}" data-reader-slider="1" aria-label="阅读进度">
            </div>
            <button class="hud-circle-btn" data-toast="切换至第2话">${ICONS.next}</button>
          </div>
          <div class="reader-actions-row">
            <button class="reader-act" data-toast="打开章节目录抽屉">${ICONS.list}<span>目录</span></button>
            <button class="reader-act" data-toast="调节阅读亮度与护眼">${ICONS.sun}<span>亮度</span></button>
            <button class="reader-act" data-nav="reading_settings">${ICONS.scrollMode}<span>模式</span></button>
            <button class="reader-act" data-toggle-fav="1">${state.isFavorited ? ICONS.heartFill : ICONS.heart}<span>${state.isFavorited ? "已藏" : "收藏"}</span></button>
            <button class="reader-act" data-nav="reading_settings">${ICONS.sliders}<span>设置</span></button>
          </div>
        </div>
        <div class="gesture-pill on-dark"></div>
      </div>
    `;
  }

  function renderPhoneContent(screenId, uiState, themeOverride) {
    switch (screenId) {
      case "home": return renderScreenHome(uiState);
      case "categories": return renderScreenCategories(uiState);
      case "favorites": return renderScreenFavorites(uiState);
      case "explore": return renderScreenExplore(uiState);
      case "history": return renderScreenHistory(uiState);
      case "search": return renderScreenSearch();
      case "settings": return renderScreenSettings(themeOverride);
      case "reading_settings": return renderScreenReadingSettings();
      case "appearance": return renderScreenAppearance(themeOverride);
      case "download_import": return renderScreenDownloadImport();
      case "comic_sources": return renderScreenComicSources();
      case "detail": return renderScreenDetail(uiState);
      case "reader": return renderScreenReader();
      default: return renderScreenExplore(uiState);
    }
  }

  function renderSpecPanel() {
    const spec = SCREEN_SPECS[state.screen] || SCREEN_SPECS.explore;
    const themeSwatches =
      state.theme === "light"
        ? [
            { name: "Canvas 暖宣纸", val: "#F8F6F3", color: "#F8F6F3" },
            { name: "Surface 抬升面", val: "#FFFFFF", color: "#FFFFFF" },
            { name: "Tonal 中性芯片", val: "#F0ECE6", color: "#F0ECE6" },
            { name: "Accent 品牌朱砂", val: "#D4381B", color: "#D4381B" }
          ]
        : state.theme === "dark"
        ? [
            { name: "Canvas 暗影厅", val: "#100D0F", color: "#100D0F" },
            { name: "Surface 炭黑卡", val: "#1A1618", color: "#1A1618" },
            { name: "Tonal 墨灰芯片", val: "#252023", color: "#252023" },
            { name: "Accent 暖珊瑚", val: "#E85A3F", color: "#E85A3F" }
          ]
        : [
            { name: "Canvas 纯黑息屏", val: "#000000", color: "#000000" },
            { name: "Surface 极暗层", val: "#0E0E0E", color: "#0E0E0E" },
            { name: "Tonal 深灰芯片", val: "#1A1A1A", color: "#1A1A1A" },
            { name: "Accent 纯白零彩", val: "#F2F2F2", color: "#F2F2F2" }
          ];

    return `
      <aside class="spec-panel">
        <div class="spec-badge-row">
          <span class="spec-pill">${spec.badge}</span>
          <span class="spec-pill neutral">布局优化 · 风格统一</span>
          <span class="spec-pill neutral">≥48dp 触控区</span>
        </div>
        <div>
          <h2>${spec.title}</h2>
          <p class="spec-lead" style="margin-top:8px;">${spec.lead}</p>
        </div>
        <ul class="spec-list">
          ${spec.points.map(([h, p]) => `<li><strong>${h}</strong>${p}</li>`).join("")}
        </ul>
        <div>
          <div class="panel-kicker" style="padding:0;margin-bottom:8px;">当前主题核心令牌</div>
          <div class="token-swatch-grid">
            ${themeSwatches
              .map(
                (s) => `
              <div class="token-swatch">
                <div class="token-dot" style="background:${s.color};"></div>
                <div class="token-meta">
                  <div class="token-name">${s.name}</div>
                  <div class="token-val">${s.val}</div>
                </div>
              </div>`
              )
              .join("")}
          </div>
        </div>
      </aside>
    `;
  }

  function render() {
    document.querySelectorAll("[data-view-mode]").forEach((b) => {
      b.classList.toggle("active", b.dataset.viewMode === state.viewMode);
    });
    document.querySelectorAll("[data-theme-btn]").forEach((b) => {
      b.classList.toggle("active", b.dataset.themeBtn === state.theme);
    });
    document.querySelectorAll("[data-ui-state]").forEach((b) => {
      b.classList.toggle("active", b.dataset.uiState === state.uiState);
    });

    const stage = document.getElementById("studio-stage");
    if (!stage) return;

    if (state.viewMode === "interactive") {
      stage.innerHTML = `
        <div class="interactive-layout">
          <nav class="screen-nav-panel">
            <div class="panel-kicker">1.5K 全量 13 页重构导航</div>
            <div class="screen-nav-list">
              ${SCREEN_ORDER.map(
                (s) => `
                <button class="screen-nav-item ${state.screen === s.id ? "active" : ""}" data-nav="${s.id}">
                  <span class="screen-nav-left">
                    <span>${s.name}</span>
                  </span>
                  <span class="screen-nav-tag">${s.tag}</span>
                </button>`
              ).join("")}
            </div>
          </nav>

          <div class="phone-frame">
            <div class="phone-screen" id="live-phone">
              ${renderPhoneContent(state.screen, state.uiState, state.theme)}
              <div class="kc-toast" id="kc-live-toast"></div>
            </div>
          </div>

          ${renderSpecPanel()}
        </div>
      `;
      const phone = document.getElementById("live-phone");
      if (phone) applyThemeAccent(phone, state.theme);
    } else if (state.viewMode === "board") {
      stage.innerHTML = `
        <div class="board-grid">
          ${SCREEN_ORDER.slice(0, 12).map(
            (s) => `
            <div class="board-card">
              <div class="board-card-head">
                <div class="board-card-title">
                  <span class="board-card-num">${s.tag}</span>
                  <span>${s.name}</span>
                </div>
                <button class="board-open-btn" data-jump-interactive="${s.id}">交互 ›</button>
              </div>
              <div class="phone-scale-wrap">
                <div class="phone-frame">
                  <div class="phone-screen board-phone">
                    ${renderPhoneContent(s.id, state.uiState, state.theme)}
                  </div>
                </div>
              </div>
            </div>`
          ).join("")}
        </div>
      `;
      stage.querySelectorAll(".board-phone").forEach((p) => applyThemeAccent(p, state.theme));
    } else if (state.viewMode === "compare") {
      const modes = [
        { id: "light", title: "浅色 · 暖宣纸 Warm Paper", badge: "Light" },
        { id: "dark", title: "深色 · 暗影厅 Warm Obsidian", badge: "Dark" },
        { id: "amoled", title: "AMOLED · 纯墨零彩 Zero-Chroma", badge: "AMOLED" }
      ];
      stage.innerHTML = `
        <div style="display:flex;justify-content:center;gap:8px;margin-bottom:22px;flex-wrap:wrap;">
          ${SCREEN_ORDER.map(
            (s) =>
              `<button class="seg-btn accent-active ${state.screen === s.id ? "active" : ""}" style="background:var(--studio-panel);border:1px solid var(--studio-border);" data-nav="${s.id}">${s.name}</button>`
          ).join("")}
        </div>
        <div class="board-grid compare-3">
          ${modes
            .map(
              (m) => `
            <div class="board-card">
              <div class="board-card-head">
                <div class="board-card-title">
                  <span class="board-card-num">${m.badge}</span>
                  <span>${m.title}</span>
                </div>
              </div>
              <div class="phone-scale-wrap">
                <div class="phone-frame">
                  <div class="phone-screen compare-phone" data-force-theme="${m.id}">
                    ${renderPhoneContent(state.screen, state.uiState, m.id)}
                  </div>
                </div>
              </div>
            </div>`
            )
            .join("")}
        </div>
      `;
      stage.querySelectorAll(".compare-phone").forEach((p) => {
        applyThemeAccent(p, p.dataset.forceTheme);
      });
    }
  }

  document.addEventListener("click", (e) => {
    const viewBtn = e.target.closest("[data-view-mode]");
    if (viewBtn) {
      state.viewMode = viewBtn.dataset.viewMode;
      render();
      return;
    }

    const themeBtn = e.target.closest("[data-theme-btn]");
    if (themeBtn) {
      state.theme = themeBtn.dataset.themeBtn;
      render();
      return;
    }

    const stateBtn = e.target.closest("[data-ui-state]");
    if (stateBtn) {
      state.uiState = stateBtn.dataset.uiState;
      render();
      return;
    }

    const jumpBtn = e.target.closest("[data-jump-interactive]");
    if (jumpBtn) {
      state.screen = jumpBtn.dataset.jumpInteractive;
      state.viewMode = "interactive";
      render();
      return;
    }

    const setThemeEl = e.target.closest("[data-set-theme]");
    if (setThemeEl) {
      state.theme = setThemeEl.dataset.setTheme;
      render();
      showToast("已切换主题外观");
      return;
    }

    const setAccentEl = e.target.closest("[data-set-accent]");
    if (setAccentEl) {
      state.accentId = setAccentEl.dataset.setAccent;
      if (state.theme !== "light") state.theme = "light";
      render();
      showToast("已应用浅色主题强调色");
      return;
    }

    const sw = e.target.closest("[data-toggle-switch]");
    if (sw) {
      const k = sw.dataset.toggleSwitch;
      if (k === "autoStrip") state.settingAutoStrip = !state.settingAutoStrip;
      if (k === "doubleZoom") state.settingDoubleZoom = !state.settingDoubleZoom;
      if (k === "tapPage") state.settingTapPage = !state.settingTapPage;
      if (k === "volPage") state.settingVolPage = !state.settingVolPage;
      if (k === "hideNav") state.settingHideNav = !state.settingHideNav;
      if (k === "cbzPack") state.settingCbzPack = !state.settingCbzPack;
      if (k === "src51") state.src51Enabled = !state.src51Enabled;
      if (k === "src18") state.src18Enabled = !state.src18Enabled;
      render();
      return;
    }

    const navEl = e.target.closest("[data-nav]");
    if (navEl) {
      state.screen = navEl.dataset.nav;
      render();
      return;
    }

    const heroShift = e.target.closest("[data-hero-shift]");
    if (heroShift) {
      const delta = parseInt(heroShift.dataset.heroShift, 10);
      state.heroIndex = (state.heroIndex + delta + COMICS.length) % COMICS.length;
      render();
      return;
    }

    const openComic = e.target.closest("[data-open-comic]");
    if (openComic) {
      state.selectedComicId = openComic.dataset.openComic;
      state.screen = "detail";
      render();
      return;
    }

    const openReader = e.target.closest("[data-open-reader]");
    if (openReader) {
      state.selectedComicId = openReader.dataset.openReader;
      state.screen = "reader";
      state.readerHudOpen = true;
      render();
      return;
    }

    const srcBtn = e.target.closest("[data-source]");
    if (srcBtn) {
      state.exploreSource = srcBtn.dataset.source;
      render();
      showToast(`已切换至 ${state.exploreSource}`);
      return;
    }

    const searchSrcBtn = e.target.closest("[data-search-src]");
    if (searchSrcBtn) {
      state.searchSource = searchSrcBtn.dataset.searchSrc;
      render();
      return;
    }

    const catRegion = e.target.closest("[data-cat-region]");
    if (catRegion) {
      state.catRegion = catRegion.dataset.catRegion;
      render();
      return;
    }

    const catGenre = e.target.closest("[data-cat-genre]");
    if (catGenre) {
      state.catGenre = catGenre.dataset.catGenre;
      render();
      return;
    }

    const catProgress = e.target.closest("[data-cat-progress]");
    if (catProgress) {
      state.catProgress = catProgress.dataset.catProgress;
      render();
      return;
    }

    const favFolder = e.target.closest("[data-fav-folder]");
    if (favFolder) {
      state.favFolder = favFolder.dataset.favFolder;
      render();
      return;
    }

    const histFilter = e.target.closest("[data-hist-filter]");
    if (histFilter) {
      state.historyFilter = histFilter.dataset.histFilter;
      render();
      return;
    }

    if (e.target.closest("[data-toggle-fav]")) {
      state.isFavorited = !state.isFavorited;
      render();
      showToast(state.isFavorited ? "已加入收藏书架" : "已取消收藏");
      return;
    }

    if (e.target.closest("[data-toggle-synopsis]")) {
      state.synopsisExpanded = !state.synopsisExpanded;
      render();
      return;
    }

    if (e.target.closest("[data-toggle-sort]")) {
      state.chapterAsc = !state.chapterAsc;
      render();
      return;
    }

    const toastEl = e.target.closest("[data-toast]");
    if (toastEl) {
      showToast(toastEl.dataset.toast);
      return;
    }

    if (e.target.closest("[data-stop-hud]")) {
      return;
    }

    if (e.target.closest("[data-toggle-hud]")) {
      state.readerHudOpen = !state.readerHudOpen;
      render();
      return;
    }
  });

  document.addEventListener("input", (e) => {
    if (e.target.matches("[data-reader-slider]")) {
      state.readerPage = parseInt(e.target.value, 10);
      const label = document.getElementById("reader-page-label");
      if (label) label.textContent = `${state.readerPage} / 69`;
    }
  });

  render();
})();
