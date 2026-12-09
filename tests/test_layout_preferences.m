function test_layout_preferences(mode)
%TEST_LAYOUT_PREFERENCES Run from the project path with tests/ on the path.
%   test_layout_preferences('validate')   Pure defaults and validation only.
%   test_layout_preferences              Also exercise hidden UI with a mock writer
%                                        when a desktop is available; no pref writes.
%   test_layout_preferences('persistence') Additionally round-trip the real key.
%   Opt in to the last test only when no other session is saving the same key.
if nargin == 0, mode = 'default'; end
assert(any(strcmp(mode,{'default','validate','persistence'})), 'Unknown test mode.');
factory = checkValidation();
if ~strcmp(mode,'validate')
    action = simunanju.actions.LayoutSettings();
    meta = action.metadata();
    assert(strcmp(meta.id,'layoutSettings') && strcmp(meta.labelZH,'布局选项…'));
    action.run(struct('DryRun',true)); % requires neither a model nor a window
    if usejava('desktop')
        edited = otherSettings(factory);
        checkDialog('cancel',edited,factory);
        checkDialog('close',edited,factory);
        checkDialog('saveDefaults',edited,factory);
        checkDialog('saveEdits',factory,edited);
    else
        fprintf('SimuNanju: no MATLAB desktop; hidden dialog tests skipped.\n');
    end
end
if strcmp(mode,'persistence'), checkPersistence(factory); end
fprintf('SimuNanju test_layout_preferences (%s): PASS\n',mode);
end

function p = checkValidation()
[p,choices] = simunanju.layoutPreferences('defaults');
expected = struct('IncludeBlocksWithoutPorts',true,'OptimizeAutoHeights',true, ...
    'OptimizeRefineHeights',true,'RefineMaxShift',12,'ApplyStyle',false, ...
    'Style',struct('InportColor','lightBlue','OutportColor','orange','ShowPropagatedSignals','off'));
assert(isequal(p,expected) && isequal(simunanju.layoutPreferences('validate',p),expected));
allowed = {'black','white','red','green','blue','yellow','magenta','cyan','gray','orange','lightBlue','darkGreen'};
assert(~isempty(choices.Colors) && all(ismember(choices.Colors,allowed)));
for k = 1:numel(choices.Colors)
    q = p; q.Style.InportColor = choices.Colors{k}; q.Style.OutportColor = string(choices.Colors{k});
    out = simunanju.layoutPreferences('validate',q);
    assert(isequal(out.Style.InportColor,q.Style.InportColor) && isequal(out.Style.OutportColor,q.Style.InportColor));
end
for shift = [0 30]
    q = otherSettings(p); q.RefineMaxShift = uint8(shift);
    out = simunanju.layoutPreferences('validate',orderfields(q));
    q.RefineMaxShift = shift;
    assert(isequal(out,q) && isa(out.RefineMaxShift,'double'));
end
reject([]); reject([p p]); reject(rmfield(p,'ApplyStyle'));
q = p; q.mode = 'auto'; reject(q);
q = p; q.Style = rmfield(q.Style,'InportColor'); reject(q);
q = p; q.Style.ForegroundColor = 'red'; reject(q);
q = p; q.Style = [p.Style p.Style]; reject(q);
for f = {'IncludeBlocksWithoutPorts','OptimizeAutoHeights','OptimizeRefineHeights','ApplyStyle'}
    q = p; q.(f{1}) = 1; reject(q);
    q.(f{1}) = [true false]; reject(q);
end
for bad = {-1,31,0.5,NaN,Inf,1+1i,[0 30],'6+6',@sin}
    q = p; q.RefineMaxShift = bad{1}; reject(q);
end
for f = {'InportColor','OutportColor'}
    for bad = {'purple','lightblue','[1 0 0]',[1 0 0],{'red'},["red","blue"]}
        q = p; q.Style.(f{1}) = bad{1}; reject(q); % even with ApplyStyle=false
    end
end
for bad = {'ON','true',true,'on; disp(1)'}
    q = p; q.Style.ShowPropagatedSignals = bad{1}; reject(q);
end
end

function p = otherSettings(p)
p.IncludeBlocksWithoutPorts = false; p.OptimizeAutoHeights = false;
p.OptimizeRefineHeights = false; p.RefineMaxShift = 30; p.ApplyStyle = true;
p.Style = struct('InportColor','green','OutportColor','yellow','ShowPropagatedSignals','on');
end

function reject(p)
expectInvalid(@() simunanju.layoutPreferences('validate',p));
end

function expectInvalid(f)
try
    f();
catch err
    if ~strcmp(err.identifier,'simunanju:layoutPreferences:InvalidSettings'), rethrow(err); end
    return
end
error('SimuNanjuTest:missingError','Invalid settings were accepted.');
end

function checkDialog(gesture,initial,target)
% Use the real dialog callbacks, but never bind the writer to setpref.
saved = initial; writes = 0;
d = simunanju.actions.LayoutSettings.createDialog(initial,@record);
owned = onCleanup(@() deleteIfLive(d)); %#ok<NASGU>
assert(strcmp(d.Visible,'off'));
assert(isequal(readDraft(d),initial));
if strcmp(gesture,'saveEdits')
    for name = {'IncludeBlocksWithoutPorts','OptimizeAutoHeights','OptimizeRefineHeights','ApplyStyle'}
        set(control(d,name{1}),'Value',target.(name{1}));
    end
    press(d,'ApplyStyle'); % programmatic Value assignment alone does not fire a click
    choose(d,'RefineMaxShift',num2str(target.RefineMaxShift));
    choose(d,'InportColor',target.Style.InportColor);
    choose(d,'OutportColor',target.Style.OutportColor);
    choose(d,'ShowPropagatedSignals',target.Style.ShowPropagatedSignals);
else
    press(d,'Defaults');
end
assert(isequal(readDraft(d),target) && writes == 0 && isequal(saved,initial));
if target.ApplyStyle, enabled = 'on'; else, enabled = 'off'; end
for name = {'InportColor','OutportColor','ShowPropagatedSignals'}
    assert(strcmp(get(control(d,name{1}),'Enable'),enabled));
end
switch gesture
    case 'cancel', press(d,'Cancel');
    case 'close',  close(d); % title-bar CloseRequestFcn
    otherwise,     press(d,'Save');
end
assert(~isgraphics(d));
if startsWith(gesture,'save')
    assert(writes == 1 && isequal(saved,target));
else
    assert(writes == 0 && isequal(saved,initial));
end
    function record(p)
        writes = writes + 1; saved = p;
    end
end

function p = readDraft(d)
for name = {'IncludeBlocksWithoutPorts','OptimizeAutoHeights','OptimizeRefineHeights','ApplyStyle'}
    p.(name{1}) = logical(get(control(d,name{1}),'Value'));
end
p.RefineMaxShift = str2double(selected(d,'RefineMaxShift'));
for name = {'InportColor','OutportColor','ShowPropagatedSignals'}
    p.Style.(name{1}) = selected(d,name{1});
end
end

function text = selected(d,tag)
h = control(d,tag); items = h.String; text = items{h.Value};
end

function choose(d,tag,text)
h = control(d,tag); index = find(strcmp(h.String,text));
assert(isscalar(index),'Missing or duplicate choice %s in %s.',text,tag);
h.Value = index;
end

function press(d,tag)
h = control(d,tag); callback = h.Callback; callback(h,[]);
end

function h = control(d,tag)
h = findall(d,'Type','uicontrol','Tag',tag);
assert(isscalar(h),'Expected exactly one control tagged %s.',tag);
end

function deleteIfLive(d)
if isgraphics(d), delete(d); end
end

function checkPersistence(factory)
group = 'SimuNanju'; key = 'LayoutPreferences';
hadGroup = ispref(group); hadKey = ispref(group,key); old = [];
if hadKey, old = getpref(group,key); end % keep the raw value, even if from an older schema
restore = onCleanup(@() restoreKey(group,key,hadGroup,hadKey,old));
if ~hadKey
    assert(isequal(simunanju.layoutPreferences(),factory) && ~ispref(group,key));
end
edited = otherSettings(factory);
simunanju.layoutPreferences('set',edited);
assert(isequal(getpref(group,key),edited) && isequal(simunanju.layoutPreferences(),edited));
assert(isequal(simunanju.layoutPreferences('defaults'),factory));
bad = edited; bad.mode = 'auto';
expectInvalid(@() simunanju.layoutPreferences('set',bad));
assert(isequal(getpref(group,key),edited),'Factory read or failed save changed the stored value.');
clear restore
assert(ispref(group,key) == hadKey && ispref(group) == hadGroup);
if hadKey, assert(isequaln(getpref(group,key),old)); end
end

function restoreKey(group,key,hadGroup,hadKey,old)
if hadKey
    setpref(group,key,old);
elseif ispref(group,key)
    rmpref(group,key);
end
% Do not delete a pre-existing group or any sibling preferences.
if ~hadGroup && ispref(group) && isempty(fieldnames(getpref(group)))
    rmpref(group);
end
end
