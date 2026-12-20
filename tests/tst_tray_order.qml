import QtQuick
import QtTest
import "../services/TrayOrder.js" as TrayOrder

TestCase {
    name: "TrayOrder"

    function test_moveToFront_data() {
        return [{tag: "one free slot", stored: 255}, {tag: "full history", stored: 256}];
    }

    function test_moveToFront(data) {
        const order = ["a"];
        while (order.length < data.stored) order.push("inactive" + order.length);
        const items = [{id: "a"}, {id: "b"}];
        const next = TrayOrder.move(order, items, 1, 0);
        compare(next.length, 256);
        compare(TrayOrder.ordered(items, next).map(item => item.id).join(","), "b,a");
        compare(next.includes("inactive1"), data.stored === 255);
        compare(order.length, data.stored);
    }
}
