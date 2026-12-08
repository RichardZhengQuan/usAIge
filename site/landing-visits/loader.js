// Only the static export of the public product page includes this loader.
(() => {
  const canonicalPage = () =>
    location.origin === "https://pmrichq.com" &&
    location.pathname === "/project/usaige/" &&
    window.top === window;

  const optedOut = () =>
    navigator.globalPrivacyControl === true ||
    [navigator.doNotTrack, window.doNotTrack, navigator.msDoNotTrack].some(
      (value) => ["1", "yes", "true"].includes(String(value).toLowerCase()),
    );

  if (!canonicalPage() || optedOut()) return;

  function loadWhenVisible() {
    if (document.prerendering || document.visibilityState !== "visible") return;
    document.removeEventListener("visibilitychange", loadWhenVisible);
    document.removeEventListener("prerenderingchange", loadWhenVisible);
    if (!canonicalPage() || optedOut() || document.getElementById("usaige-vibeloft-sdk")) return;

    const script = document.createElement("script");
    script.id = "usaige-vibeloft-sdk";
    script.src = "/project/usaige/assets/vibeloft-v1.090137471593.js";
    script.integrity = "sha384-Z9OLjEic9v4OjzcmKJ0GcqTSsyUGs2IW7GB01LghQ+KF7xBHzSajOLqMv95jUXVs";
    script.crossOrigin = "anonymous";
    script.referrerPolicy = "no-referrer";
    script.dataset.vlProductId = "0d5781ba-0024-4ef4-b25d-2853ee434456";
    script.dataset.vlAuthKey = "vl_web.ABms9507nd0NZCD_gPk4F__qMTs7kE__rxC1LJI94i4";
    document.head.appendChild(script);
  }

  document.addEventListener("visibilitychange", loadWhenVisible);
  document.addEventListener("prerenderingchange", loadWhenVisible);
  loadWhenVisible();
})();
