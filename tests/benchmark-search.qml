import QtQuick
import QtTest
import "../services/AppSearch.js" as Search
TestCase {
    name: "SearchBenchmark"
    // Reference retains the previous full-sort implementation for comparisons.
    function fullSort(index, query) {
        const words = query.split(/\s+/), matches = [];
        for (const fields of index) {
            const rank = Search.score(fields, query, false, words);
            if (rank) matches.push({entry:fields.entry,label:fields.displayName,rank:rank});
        }
        if (!matches.length) {
            for (const fields of index) {
                if (words.every(w => fields.nameWords.some(n => n.startsWith(w) || Search.near(w,n))))
                    matches.push({entry:fields.entry,label:fields.displayName,rank:10});
            }
        }
        return matches.sort(Search.order).slice(0,40);
    }
    function test_measure() {
        const index = Array.from({length:2000}, (_,i) => Search.normalize({id:"app-"+i,name:"Editor " + ((i*7919)%2000),genericName:"Text editor",keywords:["document"]}, "Editor " + ((i*7919)%2000)));
        for (const query of ["editor", "document", "edtor", "editor 19", "absent"]) {
            for (let warm=0;warm<20;warm++) { fullSort(index,query); Search.ranked(index,query); }
            const oldTimes=[], newTimes=[];
            for(let sample=0;sample<9;sample++) {
                const implementations = sample%2 ? [Search.ranked,fullSort] : [fullSort,Search.ranked];
                for (const impl of implementations) {
                    const start=Date.now();
                    for(let repeat=0;repeat<30;repeat++) impl(index,query);
                    (impl===fullSort ? oldTimes : newTimes).push((Date.now()-start)/30);
                }
            }
            oldTimes.sort((a,b)=>a-b); newTimes.sort((a,b)=>a-b);
            console.log(query, "before_ms",oldTimes[4],"after_ms",newTimes[4]);
        }
    }
}
