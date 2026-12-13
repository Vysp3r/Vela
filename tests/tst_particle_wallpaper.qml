import QtQuick
import QtTest
import ".."
TestCase {
    name: "ParticleWallpaper"
    when: windowShown
    visible: true
    width: 800; height: 600
    ParticleWallpaper { id: paper; width: 800; height: 600; animated: false }
    Component { id: pausedWallpaper; ParticleWallpaper { width: 800; height: 600; animated: false } }
    function test_time_steps_and_resume() {
        paper.phase = 0; paper.frameBudget = 0;
        paper.advanceFrame(.016); compare(paper.phase, 0);
        paper.advanceFrame(.016); compare(paper.phase, 0);
        paper.advanceFrame(.016); fuzzyCompare(paper.phase, .048, .0001);
        paper.advanceFrame(999); fuzzyCompare(paper.phase, .098, .0001);
        paper.advanceFrame(-1); fuzzyCompare(paper.phase, .098, .0001);
        paper.advanceFrame(NaN); fuzzyCompare(paper.phase, .098, .0001);
        paper.frameBudget = 0; paper.advanceFrame(.04); fuzzyCompare(paper.phase, .138, .0001);
    }
    function test_stops_when_disabled_or_hidden() {
        paper.animated = true;
        verify(paper.running);
        paper.animated = false;
        const stopped = paper.phase;
        wait(150); compare(paper.phase, stopped);
        paper.visible = false; paper.animated = true;
        verify(!paper.running);
        wait(150); compare(paper.phase, stopped);
        paper.animated = false; paper.visible = true;
    }
    function test_independent_motion_and_density() {
        verify(paper.sample(1, 5) !== paper.sample(2, 5));
        paper.options = {density: "dense"}; compare(paper.particleCount, 96);
        paper.options = {density: "sparse"}; compare(paper.particleCount, 24);
    }
    function test_resize_refreshes_paused_geometry() {
        const wallpaper = createTemporaryObject(pausedWallpaper, paper.parent);
        verify(wallpaper);
        const first = wallpaper.children.find(child => typeof child.place === "function");
        verify(first);
        const initialX = first.x;
        const phase = wallpaper.phase;
        // Height still controls the scale, so only the horizontal origin moves.
        wallpaper.width -= 50;
        const expectedX = initialX - 50 * wallpaper.sample(0, 2);
        tryVerify(() => Math.abs(first.x - expectedX) < 1e-6);
        compare(wallpaper.phase, phase);
    }
}
