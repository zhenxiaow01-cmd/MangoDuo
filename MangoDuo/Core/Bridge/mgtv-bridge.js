(function () {
  if (window.__MGTVBridgeInstalled) return;
  window.__MGTVBridgeInstalled = true;

  const observedStreams = Object.create(null);

  function postSwift(type, payload) {
    try {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.mgtvBridge) {
        window.webkit.messageHandlers.mgtvBridge.postMessage({ type, payload });
      }
    } catch (_) {}
  }

  function inspectPotentialStreamPayload(url, data) {
    if (!url || !data || typeof data !== "object") return;
    if (url.includes("player/getSource") || url.includes("player/video")) {
      try {
        const u = new URL(url, location.origin);
        const vid = u.searchParams.get("video_id") || u.searchParams.get("vid") || "";
        if (vid && data.data) {
          observedStreams[vid] = data;
          postSwift("streamObserved", { videoId: vid, payload: data });
        }
      } catch (_) {}
    }
  }

  // Passively observe fetch responses inside the authenticated mgtv.com context.
  const origFetch = window.fetch;
  if (typeof origFetch === "function") {
    window.fetch = function (...args) {
      const reqUrl = typeof args[0] === "string" ? args[0] : (args[0] && args[0].url) || "";
      return origFetch.apply(this, args).then((resp) => {
        if (reqUrl.includes("mgtv.com") && (reqUrl.includes("getSource") || reqUrl.includes("player/video"))) {
          resp.clone().json().then((j) => inspectPotentialStreamPayload(reqUrl, j)).catch(() => {});
        }
        return resp;
      });
    };
  }

  // Passively observe XMLHttpRequest responses as well.
  const origOpen = XMLHttpRequest.prototype.open;
  const origSend = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function (method, url) {
    this.__mdUrl = url;
    return origOpen.apply(this, arguments);
  };
  XMLHttpRequest.prototype.send = function () {
    this.addEventListener("load", function () {
      try {
        const url = this.__mdUrl || "";
        if (url.includes("getSource") || url.includes("player/video")) {
          const parsed = JSON.parse(this.responseText);
          inspectPotentialStreamPayload(url, parsed);
        }
      } catch (_) {}
    });
    return origSend.apply(this, arguments);
  };

  async function fetchJson(url) {
    const resp = await fetch(url, {
      credentials: "include",
      headers: { Accept: "application/json, text/plain, */*" }
    });
    if (!resp.ok) throw new Error("HTTP " + resp.status);
    return await resp.json();
  }

  function extractShowsFromDOM(channelId) {
    const results = [];
    const seen = new Set();
    const links = document.querySelectorAll('a[href*="/b/"], a[href*="/h/"]');
    for (const a of links) {
      const href = a.getAttribute("href") || "";
      const m = href.match(/\/(?:b|h)\/(\d+)(?:\/(\d+))?\.html/);
      if (!m) continue;
      const clipId = m[1] || "";
      const videoId = m[2] || "";
      const key = clipId + "-" + videoId;
      if (seen.has(key)) continue;

      const imgEl = a.querySelector("img") || (a.parentElement && a.parentElement.querySelector("img"));
      const cover = imgEl ? (imgEl.getAttribute("src") || imgEl.getAttribute("data-src") || "") : "";
      const title = (
        a.getAttribute("title") ||
        (imgEl && imgEl.getAttribute("alt")) ||
        a.textContent ||
        ""
      ).trim().replace(/\s+/g, " ");

      if (!title || title.length < 2) continue;
      seen.add(key);
      results.push({
        clipId,
        videoId,
        title,
        subtitle: "",
        coverURL: cover,
        badgeText: "",
        score: "",
        updateInfo: "",
        channelId: String(channelId || "1000")
      });
      if (results.length >= 40) break;
    }
    return results;
  }

  window.__MGTVBridge = {
    async fetchChannelFeed(channelId, page) {
      const p = Number(page) || 1;
      const cid = String(channelId || "1000");
      const candidates = [
        `https://pianku.api.mgtv.com/rider/list/pcweb/v3?allowedRC=1&platform=pcweb&channelId=${encodeURIComponent(cid)}&pn=${p}&pc=30&hudong=1&_support=10000000`,
        `https://dc.bz.mgtv.com/dynamic/v1/channel/index/${encodeURIComponent(cid)}/0/0/20/0?version=5.0&platform=4`
      ];

      for (const url of candidates) {
        try {
          const json = await fetchJson(url);
          const list = (json && json.data && (json.data.hitDocs || json.data.list)) || [];
          if (Array.isArray(list) && list.length > 0) {
            return JSON.stringify({ data: { hitDocs: list } });
          }
        } catch (_) {}
      }

      const domItems = extractShowsFromDOM(cid);
      return JSON.stringify({ items: domItems });
    },

    async search(keyword, page) {
      const q = encodeURIComponent(String(keyword || ""));
      const p = Number(page) || 1;
      const candidates = [
        `https://mobileso.bz.mgtv.com/msite/search/v2?q=${q}&pn=${p}&pc=20&source=pcweb`,
        `https://mobileso.bz.mgtv.com/pc/search/v1?q=${q}&pn=${p}&pc=20`
      ];
      for (const url of candidates) {
        try {
          const json = await fetchJson(url);
          const contents = (json && json.data && json.data.contents) || [];
          const normalized = [];
          for (const block of contents) {
            const arr = Array.isArray(block.data) ? block.data : [];
            for (const item of arr) {
              const urlStr = item.url || "";
              const m = urlStr.match(/\/(?:b|h)\/(\d+)(?:\/(\d+))?\.html/);
              const clipId = String(item.clipId || (m && m[1]) || "");
              const videoId = String(item.videoId || (m && m[2]) || "");
              if (!clipId && !videoId) continue;
              normalized.push({
                clipId,
                videoId,
                title: (item.title || "").replace(/<[^>]+>/g, ""),
                subtitle: (item.desc || item.story || "").replace(/<[^>]+>/g, ""),
                coverURL: item.img || "",
                badgeText: item.rightCorner && item.rightCorner.text ? item.rightCorner.text : "",
                score: item.score || "",
                updateInfo: item.updateInfo || "",
                channelId: "1000"
              });
            }
          }
          if (normalized.length > 0) {
            return JSON.stringify({ items: normalized });
          }
        } catch (_) {}
      }
      return JSON.stringify({ items: [] });
    },

    async fetchEpisodes(clipId, videoId, page, size) {
      const p = Number(page) || 1;
      const s = Number(size) || 50;
      const query = videoId
        ? `video_id=${encodeURIComponent(videoId)}&collection_id=${encodeURIComponent(clipId || "")}`
        : `collection_id=${encodeURIComponent(clipId || "")}`;
      const url = `https://pcweb.api.mgtv.com/episode/list?version=5.5.35&${query}&page=${p}&size=${s}&platform=4`;
      const json = await fetchJson(url);
      return JSON.stringify(json);
    },

    async fetchComments(videoId, page) {
      const p = Number(page) || 1;
      const url = `https://comment.mgtv.com/v4/comment/getCommentList?rootCommentId=0&page=${p}&subjectType=hunantv2014&subjectId=${encodeURIComponent(videoId)}&_support=10000000`;
      try {
        const json = await fetchJson(url);
        const list = (json && json.data && json.data.list) || [];
        const items = list.map((c) => ({
          id: String(c.commentId || Math.random()),
          authorName: (c.user && c.user.nickName) || "芒果观众",
          avatarURL: (c.user && c.user.headImg) || "",
          content: c.content || "",
          likeCount: Number(c.upCount || 0),
          createTimeText: c.date || ""
        }));
        return JSON.stringify({ items });
      } catch (_) {
        return JSON.stringify({ items: [] });
      }
    },

    async resolvePlayback(clipId, videoId) {
      if (observedStreams[videoId]) {
        return JSON.stringify(observedStreams[videoId]);
      }
      try {
        // Attempt direct session-authenticated metadata lookup; if tk2/DRM is required, Swift falls back cleanly to WebKit player.
        const url = `https://pcweb.api.mgtv.com/player/video?did=${encodeURIComponent(localStorage.getItem("did") || "mangoduo")}&video_id=${encodeURIComponent(videoId)}&type=pch5`;
        const json = await fetchJson(url);
        return JSON.stringify(json);
      } catch (_) {
        return JSON.stringify({ requiresWebKitFallback: true, clipId, videoId });
      }
    },

    async getLoginStatus() {
      const hasTicket = document.cookie.includes("mgtv_ticket") || document.cookie.includes("HDCN") || document.cookie.includes("uuid");
      try {
        const json = await fetchJson("https://i.mgtv.com/user/info?platform=pcweb");
        const u = (json && json.data) || {};
        if (u.uuid || u.nickname) {
          return JSON.stringify({
            isLoggedIn: true,
            nickname: u.nickname || "芒果会员",
            avatarURL: u.avatar || "",
            isVIP: Boolean(u.isVip || u.vip),
            vipLabel: u.isVip ? "已同步芒果TV VIP 权益" : "已登录芒果TV账号"
          });
        }
      } catch (_) {}
      return JSON.stringify({
        isLoggedIn: hasTicket,
        nickname: hasTicket ? "已登录芒果账号" : "未登录",
        avatarURL: "",
        isVIP: false,
        vipLabel: hasTicket ? "已复用本地网页登录态" : "登录芒果TV账号同步会员与追剧记录"
      });
    },

    applyCleanPlayerCSS() {
      if (document.getElementById("__md_clean_css")) return;
      const style = document.createElement("style");
      style.id = "__md_clean_css";
      style.textContent = `
        html, body {
          margin: 0 !important;
          padding: 0 !important;
          background: #000 !important;
          overflow: hidden !important;
        }
        header, nav, footer, aside, .m-header, .m-footer, .m-sidebar, .m-comment,
        .m-play-aside, .c-player-aside, .download-guide, .open-app-banner,
        [class*="download"], [class*="banner"], [class*="popup"], [class*="recommend"] {
          display: none !important;
          visibility: hidden !important;
        }
        video {
          position: fixed !important;
          inset: 0 !important;
          width: 100vw !important;
          height: 100vh !important;
          object-fit: contain !important;
          background: #000 !important;
          z-index: 2147483640 !important;
        }
      `;
      document.head.appendChild(style);
    },

    controlVideo(action, value) {
      const v = document.querySelector("video");
      if (!v) return null;
      if (action === "play") v.play().catch(() => {});
      if (action === "pause") v.pause();
      if (action === "seek" && typeof value === "number") v.currentTime = Math.max(0, value);
      if (action === "rate" && typeof value === "number") v.playbackRate = value;
      if (action === "aspect") v.style.objectFit = value === "fill" ? "cover" : "contain";
      return {
        currentTime: v.currentTime || 0,
        duration: Number.isFinite(v.duration) ? v.duration : 0,
        paused: v.paused
      };
    }
  };

  postSwift("bridgeReady", { href: location.href });
})();
