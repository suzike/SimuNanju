function test_auto_connect()
%TEST_AUTO_CONNECT R2023b regression for name-matched auto connection.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_ac_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
addSub(mdl,'A','inA','sigOut');
addSub(mdl,'B','sigOut','outB');
add_block('built-in/Inport',[mdl '/inA'],'Position',[20 100 50 114]);
add_block('built-in/Outport',[mdl '/outB'],'Position',[500 100 530 114]);
ctx=simunanju.Context(mdl,{});
checkSelection(mdl,ctx);
r=simunanju.ops.autoConnect(ctx,struct('IgnoreCase',false));
assert(numel(r.added)==3,'Expected three connections, got %d.',numel(r.added));
assert(get_param(get_param([mdl '/A'],'PortHandles').Inport(1),'Line')>0,'A input is not connected.');
assert(get_param(get_param([mdl '/A'],'PortHandles').Outport(1),'Line')>0,'A output is not connected.');
assert(get_param(get_param([mdl '/B'],'PortHandles').Inport(1),'Line')>0,'B input is not connected.');
assert(get_param(get_param([mdl '/outB'],'PortHandles').Inport(1),'Line')>0,'Outport block is not connected.');
ctx.undoStack().undo();
assert(all(arrayfun(@(p) get_param(p,'Line')==-1, ...
    [get_param([mdl '/A'],'PortHandles').Inport(1),get_param([mdl '/B'],'PortHandles').Inport(1)])),'Undo left connections.');
ctx.undoStack().redo();
assert(get_param(get_param([mdl '/B'],'PortHandles').Inport(1),'Line')>0,'Redo did not reconnect.');
% Ambiguity: a second source with the same name must not connect.
ctx.undoStack().undo();
add_block('built-in/Inport',[mdl '/sigOut'],'Position',[20 200 50 214]);
ctx2=simunanju.Context(mdl,{});
r2=simunanju.ops.autoConnect(ctx2,struct('IgnoreCase',false));
assert(any(r2.ambiguous=="sigOut"),'Ambiguous name was not reported.');
assert(get_param(get_param([mdl '/B'],'PortHandles').Inport(1),'Line')==-1,'Ambiguous name was connected.');
% Scope comes from the actual menu selection, not just a manual option.
ctx2.undoStack().undo();
set_param([mdl '/A'],'Selected','on');
simunanju.dispatch('autoConnect',mdl);
assert(get_param(get_param([mdl '/A'],'PortHandles').Inport(1),'Line')>0);
assert(get_param(get_param([mdl '/outB'],'PortHandles').Inport(1),'Line')==-1, ...
    'Selected A connected an unrelated B -> outB pair.');
fprintf('test_auto_connect: all assertions passed\n');
end

function checkSelection(mdl,ctx)
% An inapplicable selection must never turn into an empty-canvas pass.
a=simunanju.actions.AutoConnect(); st=ctx.undoStack(); depth=st.depth();
cb=struct('uiObject',get_param(mdl,'Object'));
assert(a.isEnabled(ctx) && strcmp(a.menuItem(cb).state,'Enabled'));
for bad={{[mdl '/A'],[mdl '/B']},{[mdl '/A/inA']},{[mdl '/missing']},{-1}}
    selected=simunanju.Context(mdl,bad{1});
    assert(~a.isEnabled(selected));
    mustReject(@()a.run(selected),'simunanju:autoConnect:Selection');
end
set_param([mdl '/A'],'Selected','on'); set_param([mdl '/B'],'Selected','on');
assert(strcmp(a.menuItem(cb).state,'Disabled'));
mustReject(@()simunanju.dispatch('autoConnect',mdl),'simunanju:dispatch:disabled');
set_param([mdl '/A'],'Selected','off'); set_param([mdl '/B'],'Selected','off');
l=add_line(mdl,[40 300;120 300]); set_param(l,'Selected','on');
assert(strcmp(a.menuItem(cb).state,'Disabled'));
mustReject(@()simunanju.dispatch('autoConnect',mdl),'simunanju:dispatch:disabled');
delete_line(l);
note=Simulink.Annotation(mdl,'not a wiring request');
set_param(note.Handle,'Selected','on');
assert(strcmp(a.menuItem(cb).state,'Disabled'));
mustReject(@()simunanju.dispatch('autoConnect',mdl),'simunanju:dispatch:disabled');
set_param(note.Handle,'Selected','off');
assert(isempty(get_param(mdl,'Lines')) && st.depth()==depth && ~st.canRedo());
end

function mustReject(f,id)
try
    f();
catch ME
    assert(strcmp(ME.identifier,id),'Unexpected rejection: %s',ME.message); return
end
error('test:autoConnect:Accepted','Selection unexpectedly accepted.');
end

function addSub(mdl,name,inName,outName)
b=[mdl '/' name]; add_block('built-in/SubSystem',b,'Position',[150 80 260 150]);
lines=find_system(b,'FindAll','on','Type','line'); if ~isempty(lines), delete_line(lines); end
for x={'In1','Out1'}
    p=[b '/' x{1}]; if getSimulinkBlockHandle(p)>0, delete_block(p); end
end
add_block('built-in/Inport',[b '/' inName],'Position',[20 30 50 44]);
add_block('built-in/Outport',[b '/' outName],'Position',[180 30 210 44]);
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
