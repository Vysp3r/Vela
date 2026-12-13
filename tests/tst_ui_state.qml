import QtQuick
import QtTest
import "../launcher/UiState.js" as UiState

TestCase {
    name: "UiState"
    function test_explicitFieldsAndIndependentValues() {
        const source={uiStateKey:"editor",uiStateFields:["draft"],draft:{name:"Pending"},password:"secret",children:[]};
        const state=UiState.capture(source);
        compare(JSON.stringify(state), '{"editor":{"draft":{"name":"Pending"}}}');
        source.draft.name="Changed";
        compare(state.editor.draft.name,"Pending");
        const target={uiStateKey:"editor",uiStateFields:["draft"],draft:{},children:[]};
        UiState.restore(target,state);
        compare(target.draft.name,"Pending");
    }
    function test_defaultsKeepBindingsAndEditsRestore() {
        const source={uiStateKey:"schedule",uiStateFields:["time"],uiStateDefaults:{time:"07:00"},time:"07:00",children:[]};
        const unchanged=UiState.capture(source);
        source.time="08:45";
        const edited=UiState.capture(source);
        const target={uiStateKey:"schedule",uiStateFields:["time"],time:"09:00",children:[]};
        UiState.restore(target,unchanged);compare(target.time,"09:00");
        UiState.restore(target,edited);compare(target.time,"08:45");
    }
    function test_nestedPinAndCaptureOverride() {
        const child={retainUi:true,uiStateKey:"shortcuts",uiStateFields:["rows"],rows:[],children:[],captureUiState:()=>({rows:[{key:"F12"}]})};
        const parent={children:[child]};
        verify(UiState.pinned(parent));child.retainUi=false;verify(!UiState.pinned(parent));
        compare(UiState.capture(parent).shortcuts.rows[0].key,"F12");
    }
}
