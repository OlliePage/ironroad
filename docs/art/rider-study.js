// A review of the checked-in 8-frame cycling strips. Each outfit moves as one stack.
function riderStudy(item, build) {
  const viewport = document.createElement("div");
  viewport.className = "rider";
  viewport.style.cssText = "position:relative;overflow:hidden;width:100%;aspect-ratio:600/432";
  const track = document.createElement("div");
  track.style.cssText = "position:absolute;inset:0";
  const layers = catalogue.cycling[item];
  const loaded = layers[build].map(file => {
    const img = document.createElement("img");
    img.alt = "";
    img.style.cssText = "position:absolute;top:0;left:0;height:100%;width:800%;max-width:none";
    img.src = "../../design/assets/own-body/TrainRideTurn/" + file;
    track.append(img);
    return img.decode();
  });
  viewport.append(track);
  Promise.all(loaded).then(() => {
    if (!track.isConnected) return;
    const cycle = track.animate([{ transform: "translateX(0)" }, { transform: "translateX(-800%)" }],
        { duration: 800, iterations: Infinity, easing: "steps(8, end)" });
    cycle.startTime = document.timeline.currentTime;
    if (viewport.dataset.paused) cycle.pause();
  }).catch(() => { viewport.textContent = "Missing riding layer. Check the item audit."; });
  return viewport;
}
