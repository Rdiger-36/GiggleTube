// Opens the video of this page in GiggleTube. Safari asks the user before it leaves the page.
(() => {
  if (window.top !== window) return;
  const url = new URL(location.href);
  const path = url.pathname.split("/").filter(Boolean);
  const id = url.hostname === "youtu.be" ? path[0]
    : path[0] === "watch" ? url.searchParams.get("v")
    : ["shorts", "live"].includes(path[0]) ? path[1] : null;
  if (!/^[\w-]{11}$/.test(id ?? "")) return;
  // Someone who declines or comes back wants the page, so each tab asks once per video.
  const key = "giggletube-opened";
  if (sessionStorage.getItem(key) === id) return;
  sessionStorage.setItem(key, id);
  const start = url.searchParams.get("t");
  location.href = `giggletube://watch?v=${id}${start ? `&t=${encodeURIComponent(start)}` : ""}`;
})();
