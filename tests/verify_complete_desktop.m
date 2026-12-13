function p=verify_complete_desktop(p)
%VERIFY_COMPLETE_DESKTOP R2023b live-menu check across command boundaries.
% Run each line separately at the desktop prompt, NOT as a script or loop:
%   addpath(pwd,'tests'); p=verify_complete_desktop('slrgex_sf_car');
%   p=verify_complete_desktop(p);   % inspect applied geometry, undo
%   p=verify_complete_desktop(p);   % inspect restoration, redo
%   p=verify_complete_desktop(p);   % inspect replay, close just this test copy
% Also accepts slrgex_fuelsys. The shipped model is never opened or saved.
assert(usejava('desktop'),'Use separate commands in the MATLAB desktop.');
if ~isstruct(p)
    model=char(p);
    assert(ismember(string(model),["slrgex_sf_car","slrgex_fuelsys"]),'Unknown desktop test model.');
    path0=path; restore=onCleanup(@()path(path0));
    demos=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos'); addpath(demos,'-end');
    [file,folderGuard]=diagnosticCopy(fullfile(demos,[model '.slx']),true);
    [~,name]=fileparts(file); assert(~bdIsLoaded(name));
    h=load_system(file); obj=get_param(h,'Object');
    p=struct('name',name,'handle',h,'owner',obj,'file',file,'hash',Simulink.getFileChecksum(file), ...
        'mode',get_param(0,'LineUpdate'),'stage','applied','folderGuard',folderGuard);
    p.modelGuard=onCleanup(@()closeOwned(h,obj));
    open_system(name,'window'); set_param(name,'ZoomFactor','FitSystem');
    assert(strcmp(get_param(h,'Dirty'),'off'));
    p.before=snapshot(name); p.stack=simunanju.undo.ActionStack.of(name); assert(p.stack.depth()==0);
    info=struct('uiObject',obj); action=simunanju.actions.CompleteLayout(); menu=action.menuItem(info);
    assert(strcmp(menu.state,'Enabled')); callback=menu.callback; callback(info);
    assert(p.stack.depth()==1 && contains(p.stack.peekUndoName(),'一键综合布局'));
    p.after=snapshot(name);
    assert(isequaln(p.after.semantic,p.before.semantic) && isequal(p.after.tree,p.before.tree) && ...
        isequal(p.after.ids,p.before.ids) && ~isequaln(p.after.geometry,p.before.geometry));
    fprintf('Applied: %d -> %d crossings, %d -> %d bends. Return to the prompt.\n', ...
        p.before.q.numCrossings,p.after.q.numCrossings,p.before.q.numBends,p.after.q.numBends);
    return
end
assert(bdIsLoaded(p.name) && get_param(p.name,'Handle')==p.handle && isequal(get_param(p.handle,'Object'),p.owner) && ...
    strcmp(get_param(p.handle,'FileName'),p.file) && strcmp(p.hash,Simulink.getFileChecksum(p.file)) && ...
    strcmp(p.mode,get_param(0,'LineUpdate')),'Test binding, disk file or editor preference changed.');
current=snapshot(p.name);
switch p.stage
    case 'applied'
        assert(isequaln(p.after,current) && p.stack.depth()==1,'Editor changed the result after writeback.');
        simunanju.dispatch('undoLastEdit',p.name); p.stage='undone';
        fprintf('Writeback verified; undo issued. Return to the prompt.\n');
    case 'undone'
        assert(isequaln(p.before,current) && p.stack.depth()==0 && p.stack.canRedo(),'Undo changed geometry after return.');
        simunanju.dispatch('redoLastEdit',p.name); p.stage='redone';
        fprintf('Undo verified; redo issued. Return to the prompt.\n');
    case 'redone'
        assert(isequaln(p.after,current) && p.stack.depth()==1 && ~p.stack.canRedo(),'Redo changed geometry after return.');
        reg=simunanju.undo.ActionStack.registry(); assert(isKey(reg,p.name) && reg(p.name)==p.stack);
        remove(reg,p.name); delete(p.modelGuard); delete(p.folderGuard); p=[];
        fprintf('PASS editor: writeback, undo, redo, original SLX and LineUpdate.\n');
    otherwise
        error('Unexpected checkpoint.');
end
end

function f=snapshot(name)
[f.semantic,f.geometry,f.tree]=simunanju.layout.diagramSignature(name);
f.style=simunanju.layout.styleSnapshot(name); guard=simunanju.layout.selectionGuard(name,strings(0,1));
f.notes=guard.annotations; f.q=simunanju.metrics.layoutMetrics(name);
f.ids=sort(find_system(name,'SearchDepth',1,'FindAll','on','FollowLinks','off','Type','line'));
end

function closeOwned(h,obj)
if ishandle(h) && isequal(get_param(h,'Object'),obj),close_system(h,0);end
end
