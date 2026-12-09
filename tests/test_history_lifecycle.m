function test_history_lifecycle()
% A reopened same-name model must never inherit or replay old closures.
[~,id]=fileparts(tempname); name=['snj_life_' id(end-8:end)];
h=new_system(name,'Model','ErrorIfShadowed'); cleanup=onCleanup(@() tidy(h,name));
st=simunanju.undo.ActionStack.of(name); st.push('old command',@() error('test:replayed','Old command ran!'));
assert(st.canUndo()); close_system(h,0);
assert(~st.canUndo());
newh=new_system(name,'Model','ErrorIfShadowed'); newCleanup=onCleanup(@() tidy(newh,name));
assert(~st.canUndo());
fresh=simunanju.undo.ActionStack.of(name); assert(fresh~=st && fresh.depth()==0 && ~fresh.canUndo());
try
    st.undo(); error('test:staleAllowed','A stale stack was allowed to replay.');
catch ME
    assert(strcmp(ME.identifier,'simunanju:undo:staleSystem'),'%s',ME.message);
end
assert(strcmp(get_param(newh,'Dirty'),'off') && ~fresh.canRedo());
fprintf('PASS history lifecycle: closed diagram and same-name replacement cannot replay stale edits.\n');
end
function tidy(h,key)
if ishandle(h),close_system(h,0);end
reg=simunanju.undo.ActionStack.registry(); if isKey(reg,key),remove(reg,key);end
end
