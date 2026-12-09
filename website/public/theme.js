(() => {
  const system = window.matchMedia("(prefers-color-scheme: dark)");
  let preference;
  try {
    preference = localStorage.getItem("dewshot-theme");
  } catch {
    // Follow the system when browser storage is unavailable.
  }
  document.documentElement.dataset.theme =
    preference === "dark" || (preference !== "light" && system.matches)
      ? "dark"
      : "light";
})();
