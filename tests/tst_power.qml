import QtQuick
import QtTest
import "../services/PowerLogic.js" as PowerLogic

TestCase {
    name: "PowerLogic"
    function test_chargeUnits() {
        compare(PowerLogic.percentage(0.54), 54);
        compare(PowerLogic.percentage(1), 100);
        compare(PowerLogic.percentage(-1), -1);
        compare(PowerLogic.percentage(NaN), -1);
        compare(PowerLogic.percentage(54), -1);
    }
    function test_warningEscalationAndHysteresis() {
        let result = PowerLogic.warning(0, 15, true);
        verify(result.notify); compare(result.level, 1);
        verify(!PowerLogic.warning(1, 14, true).notify);
        verify(!PowerLogic.warning(1, 17, true).notify);
        verify(!PowerLogic.warning(1, 15, true).notify);
        result = PowerLogic.warning(1, 5, true);
        verify(result.notify); compare(result.level, 2);
        verify(!PowerLogic.warning(2, 7, true).notify);
        verify(!PowerLogic.warning(2, 4, true).notify);
        compare(PowerLogic.warning(2, 30, true).level, 0);
        compare(PowerLogic.warning(2, 4, false).level, 0);
        verify(!PowerLogic.warning(0, -1, true).notify);
    }
    function test_timeEstimates() {
        compare(PowerLogic.duration(0), "");
        compare(PowerLogic.duration(-60), "");
        compare(PowerLogic.duration(3600), "1 h 0 min");
        compare(PowerLogic.duration(90), "2 min");
    }
}
