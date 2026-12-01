for (const el of document.querySelectorAll("[data-i18n]")) el.textContent = messenger.i18n.getMessage(el.dataset.i18n);

const input = document.getElementById("token");
const status = document.getElementById("status");
messenger.storage.local.get("token").then((v) => (input.value = v.token || ""));

document.getElementById("save").addEventListener("click", async () => {
  const token = input.value.trim();
  await messenger.storage.local.set({ token });
  try {
    const res = await fetch("http://127.0.0.1:47819/state", { headers: { "X-Mailbridge-Token": token } });
    status.textContent = messenger.i18n.getMessage(res.ok ? "optionsOk" : "optionsBadToken");
  } catch {
    status.textContent = messenger.i18n.getMessage("optionsNoBridge");
  }
});
