function [p, choices] = layoutPreferences(operation, value)
%LAYOUTPREFERENCES Read or explicitly save SimuNanju layout settings.
%   p = simunanju.layoutPreferences() reads the saved settings, or factory
%   settings if none exist. Reading never creates or repairs a preference.
%   p = simunanju.layoutPreferences('defaults') ignores saved preferences.
%   p = simunanju.layoutPreferences('validate',p) checks a complete scalar
%   struct without I/O. Flags must be logical scalars; RefineMaxShift is an
%   integer from 0 to 30 px. Style values are literal names, not expressions.
%   simunanju.layoutPreferences('set',p) validates before writing one key.
%   [~,choices] = simunanju.layoutPreferences('defaults') also returns the
%   allowed dropdown values, separate from the settings struct.

group = 'SimuNanju'; key = 'LayoutPreferences';
factory = struct('IncludeBlocksWithoutPorts',true, 'OptimizeAutoHeights',true, ...
    'OptimizeRefineHeights',true, 'RefineMaxShift',12, 'ApplyStyle',false, ...
    'Style',struct('InportColor','lightBlue', 'OutportColor','orange', ...
                   'ShowPropagatedSignals','off'));
% R2023b Simulink / Common Block Properties / BackgroundColor (named values).
choices.Colors = {'black','white','red','green','blue','yellow','magenta', ...
                  'cyan','gray','orange','lightBlue','darkGreen'};
choices.ShowPropagatedSignals = {'off','on'};
choices.RefineMaxShift = 0:30;

if nargin == 0
    p = factory;
    % Three-argument getpref would persist its default on a first read.
    if ispref(group,key)
        stored = getpref(group,key);
        try
            p = validateSettings(stored,factory,choices);
        catch err
            if ~strcmp(err.identifier,'simunanju:layoutPreferences:InvalidSettings')
                rethrow(err);
            end
            warning('simunanju:layoutPreferences:InvalidStoredSettings', ...
                '已存布局选项无效，暂用工厂值；原设置未改写。%s',err.message);
        end
    end
    return
end

op = textScalar(operation);
if nargin == 1 && strcmp(op,'defaults')
    p = factory;
elseif nargin == 2 && any(strcmp(op,{'validate','set'}))
    p = validateSettings(value,factory,choices);
    if strcmp(op,'set')
        setpref(group,key,p);
    end
else
    error('simunanju:layoutPreferences:Usage', ...
        '请使用 layoutPreferences()、(''defaults'')、(''validate'',p) 或 (''set'',p)。');
end
end

function p = validateSettings(value,factory,choices)
requireFields(value,factory,'布局选项');
requireFields(value.Style,factory.Style,'Style');
p = factory; % canonical field order, irrespective of input order
flags = {'IncludeBlocksWithoutPorts','OptimizeAutoHeights','OptimizeRefineHeights','ApplyStyle'};
for k = 1:numel(flags)
    name = flags{k}; v = value.(name);
    if ~islogical(v) || ~isscalar(v) || isobject(v)
        invalid('%s 必须是标量 true 或 false。',name);
    end
    p.(name) = full(v);
end
v = value.RefineMaxShift;
if isobject(v) || ~isnumeric(v) || ~isreal(v) || ~isscalar(v) || ...
        ~ismember(double(v),choices.RefineMaxShift)
    invalid('RefineMaxShift 必须是 0 到 30 之间的整数（像素）。');
end
p.RefineMaxShift = full(double(v));
p.Style.InportColor = literal(value.Style.InportColor,choices.Colors,'Style.InportColor');
p.Style.OutportColor = literal(value.Style.OutportColor,choices.Colors,'Style.OutportColor');
p.Style.ShowPropagatedSignals = literal(value.Style.ShowPropagatedSignals, ...
    choices.ShowPropagatedSignals,'Style.ShowPropagatedSignals');
end

function requireFields(value,expected,where)
if ~isstruct(value) || ~isscalar(value)
    invalid('%s 必须是标量结构体。',where);
end
actual = fieldnames(value); names = fieldnames(expected);
extra = setdiff(actual,names); missing = setdiff(names,actual);
if ~isempty(extra), invalid('%s 不支持字段 %s。',where,strjoin(extra,', ')); end
if ~isempty(missing), invalid('%s 缺少字段 %s。',where,strjoin(missing,', ')); end
end

function s = literal(value,allowed,name)
s = textScalar(value);
if ~any(strcmp(s,allowed))
    invalid('%s 只接受以下值：%s。',name,strjoin(allowed,', '));
end
end

function s = textScalar(v)
s = '';
if ischar(v) && isrow(v)
    s = v;
elseif isstring(v) && isscalar(v) && ~ismissing(v)
    s = char(v);
end
end

function invalid(varargin)
error('simunanju:layoutPreferences:InvalidSettings',varargin{:});
end
