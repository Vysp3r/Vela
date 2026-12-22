#!/bin/bash
# Exercise the real bindings in isolation. Count calls without introducing QML
# property notifications into the measured dependency graph.
set -euo pipefail
cd "$(dirname "$0")/.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cp services/{AppSearch,SearchProviders,LauncherCatalog,SettingsDestinations,Email}.js "$dir"
{
    cat <<'QML'
import QtQuick
import QtTest
import "AppSearch.js" as AppSearch
import "LauncherCatalog.js" as Catalog
import "SearchProviders.js" as SearchProviders
TestCase {
    id: window
    name: "LauncherBindings"
    property var counts: ({build:0, rank:0})
    property var applications: []
    property QtObject appState: QtObject {
        property bool launcherOpen: false
        property string searchText: ""
    }
    property QtObject preferences: QtObject {
        property string prefix: ""
        function appName(entry) { return prefix + entry.name; }
    }
QML
    sed -n '/property var results:/p; /readonly property bool searchIndexActive:/,/^    function launch(/ { /function launch(/d; /function buildSearchIndex()/a\        counts.build++;
        /const apps = AppSearch.ranked/i\        counts.rank++;
        p
    }' launcher/LauncherWindow.qml
    cat <<'QML'
    function test_lifetime() {
        function check(build, rank, length) {
            compare(searchIndex.length, length);
            compare(counts.build, build);
            compare(counts.rank, rank);
        }
        applications = [{name:"Power", id:"one"}];
        appState.launcherOpen = true;
        check(0,0,0);
        appState.searchText = "pow";
        check(1,1,1);
        appState.searchText = "power";
        compare(results[0].id,"one");
        check(1,2,1);
        preferences.prefix = "My ";
        check(2,3,1);
        compare(searchIndex[0].displayName,"My Power");
        applications = [];
        check(3,4,0);
        appState.searchText = "monitors";
        check(3,5,0);
        compare(results[0].destination,"displays");
        appState.searchText = " ";
        check(3,5,0);
        applications = [{name:"New", id:"two"}];
        appState.searchText = "new";
        check(4,6,1);
        appState.launcherOpen = false;
        check(4,6,0);
        compare(results.length,0);
        appState.launcherOpen = true;
        check(5,7,1);
        appState.launcherOpen = false;
        compare(search("new")[0].id,"two");
        check(6,8,0);
        preferences.prefix = "";

        applications = [{name:"Chess", id:"chess", categories:["Game"]}];
        appState.searchText = "category:";
        appState.launcherOpen = true;
        const catalog = activeCategories;
        compare(results[0].id, "game");
        appState.searchText = "category:gr";
        verify(activeCategories === catalog);
        compare(results.length, 0);
        applications = [{name:"Paint", id:"paint", categories:["Graphics"]}];
        verify(activeCategories !== catalog);
        compare(results[0].id, "graphics");
        appState.searchText = "paint";
        compare(activeCategories, null);
        appState.launcherOpen = false;
    }
    function proc(file) {
        const xhr = new XMLHttpRequest();
        xhr.open("GET", "file:///proc/self/" + file, false);
        xhr.send();
        return xhr.responseText;
    }
    function memory() {
        const rollup = proc("smaps_rollup");
        return [Number(/^Pss:\s+(\d+)/m.exec(rollup)[1]), Number(/^Private_Dirty:\s+(\d+)/m.exec(rollup)[1])];
    }
    function cpu() {
        const fields = proc("stat").split(" ");
        return Number(fields[13]) + Number(fields[14]);
    }
    function stats(values) {
        values.sort((a,b) => a-b);
        return [values[Math.floor(values.length/2)], values[Math.ceil(values.length*.95)-1]];
    }
    function test_measure() {
        appState.searchText = "";
        appState.launcherOpen = true;
        for (const size of [2000, 8000]) {
            applications = Array.from({length:size}, (_,i) => ({id:"fixture-"+i,name:"Editor "+i,genericName:"Text editor",keywords:["document"]}));
            for (const query of ["editor","19 edi","edtor","absent"]) {
                counts.build = counts.rank = 0;
                const first = [], warm = [];
                let start, before, peak = [0,0];
                for (let i=0; i<45; i++) {
                    if (i === 5) { before = memory(); start = cpu(); }
                    appState.searchText = "";
                    let t = Date.now();
                    appState.searchText = query;
                    if (i >= 5) first.push(Date.now()-t);
                    appState.searchText = "e";
                    t = Date.now();
                    appState.searchText = query;
                    if (i >= 5) warm.push(Date.now()-t);
                    if (i%5 === 4) peak = memory().map((v,j)=>Math.max(v,peak[j]));
                }
                console.log(JSON.stringify({size,query,first:stats(first),warm:stats(warm),ticks:cpu()-start,
                    counts,before,peak,end:memory()}));
                appState.searchText = "";
            }
        }
        applications = [];
        const times = [];
        for (let i=0;i<25;i++) {
            const start = Date.now();
            for(let j=0;j<500;j++) search(["power","settings","night light","absent"][j%4]);
            if (i>=5) times.push((Date.now()-start)/500);
        }
        console.log("Settings ms",stats(times));
    }
}
QML
} > "$dir/launcher.qml"
QML_XHR_ALLOW_FILE_READ=1 QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input "$dir/launcher.qml" "$@"
