function test_isolated_preview()
%TEST_ISOLATED_PREVIEW Rejecting a candidate must not even touch line handles.
folder = tempname; mkdir(folder); [~,u]=fileparts(folder);
mdl=['snj_guard_' u(max(1,end-7):end)];
h=new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() tidy(h,folder)); %#ok<NASGU>
file=fullfile(folder,[mdl '.slx']); out=fullfile(folder,'results');
a=[mdl '/Command']; b=[mdl '/Readback'];
add_block('built-in/Constant',a,'Position',[50 50 80 80],'Value','17');
add_block('built-in/Outport',b,'Position',[230 55 260 75]);
l=add_line(mdl,'Command/1','Readback/1','autorouting','on');
set_param(l,'Name','request'); p=get_param(a,'PortHandles');
set_param(p.Outport,'DataLogging','on','DataLoggingNameMode','Custom','DataLoggingName','request_trace','TestPoint','on');
save_system(h,file);
[s0,g0]=simunanju.layout.diagramSignature(mdl); bytes0=readBytes(file);
models0=sort(find_system('SearchDepth',0,'Type','block_diagram'));
stack=simunanju.undo.ActionStack.of(mdl); depth0=stack.depth();
r=simunanju.previewLayout(mdl,'OutputDir',out,'OpenPreview',false,'Strategies',"route-only");
assert(~r.accepted && isempty(r.file) && ~any([r.trials.accepted]),'An identical route must be rejected.');
[s1,g1]=simunanju.layout.diagramSignature(mdl);
assert(isequaln(s0,s1) && isequaln(g0,g1) && isequal(bytes0,readBytes(file)),'Reject changed source.');
assert(strcmp(get_param(mdl,'Dirty'),'off') && get_param(p.Outport,'Line')==l && stack.depth()==depth0);
assert(isempty(dir(fullfile(out,'*.slx'))) && isequal(models0,sort(find_system('SearchDepth',0,'Type','block_diagram'))));
set_param(a,'Value','23');
try
    simunanju.previewLayout(mdl,'OutputDir',out,'OpenPreview',false);
    error('test:NoError','Dirty input was accepted.');
catch ME
    assert(strcmp(ME.identifier,'simunanju:preview:Unsaved'),'%s',ME.message);
end
assert(strcmp(get_param(a,'Value'),'23') && strcmp(get_param(mdl,'Dirty'),'on') && isequal(bytes0,readBytes(file)));
fprintf('PASS preview rejection: file bytes, points, endpoints, signal name/logging, original handle, history and loaded models unchanged; unsaved edits retained.\n');
end
function bytes=readBytes(file)
f=fopen(file,'rb'); assert(f>=0); c=onCleanup(@() fclose(f)); %#ok<NASGU>
bytes=fread(f,inf,'*uint8');
end
function tidy(h,folder)
if ishandle(h), close_system(h,0); end
if isfolder(folder), rmdir(folder,'s'); end
end
