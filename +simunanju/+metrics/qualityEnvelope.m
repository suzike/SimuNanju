function [ok,reason,report] = qualityEnvelope(base,candidate,strategy)
%QUALITYENVELOPE Guard against catastrophic geometry growth in auto layouts.
%   The ordinary quality gate protects topology and routing defects. This
%   envelope adds a deliberately broad compactness guard for placement
%   candidates, so eliminating one defect cannot produce an unusable canvas.
%
%   [ok,reason,report] = qualityEnvelope(base,candidate,strategy) returns the
%   measured ratios, limits, warnings, and violations. Missing or unmeasured
%   continuous fields are reported as warnings and are never treated as zero.
%   Refinement and routing-only strategies keep the envelope advisory.

if nargin < 3, strategy = ""; end
strategy = string(strategy);
if ~isscalar(strategy), error('simunanju:metrics:EnvelopeStrategy', ...
        'strategy must be a scalar string or character vector.'); end

hard = ismember(strategy, [
    "auto","complete","selection-auto","axis-flow", ...
    "port-layers","classic-chain","port-layers-pitch","port-layers-balanced","port-layers-balanced-split", ...
    "anchored-columns","components","lane-refine","route-only", ...
    "direct-paths","best-local","fan-trunks","tight-rows", ...
    "sift","sift-ports","port-chains","port-chains-by-signal", ...
    "virtual-flow"]);

% The first version intentionally uses a broad limit. It blocks catastrophic
% expansion while leaving room for a graph that starts as a random scatter.
% These limits are relative to the actual candidate input, never to a frozen
% human layout.
if hard
    ratioLimit = 8;
    aspectLimit = 16;
else
    ratioLimit = 10;
    aspectLimit = 24;
end
fields = ["layoutArea","totalLineLength","layoutWidth","layoutHeight"];
ratios = struct(); limits = struct(); warnings = strings(0,1); violations = strings(0,1);
for name = fields
    key = char(name);
    [b,bok] = scalarMetric(base,key);
    [c,cok] = scalarMetric(candidate,key);
    if bok && cok && b > 0
        ratio = c/b;
        ratios.(key) = ratio;
        limits.(key) = ratioLimit;
        if hard && ratio > ratioLimit + 32*eps(max([1,b,c]))
            violations(end+1,1) = sprintf('%s %.3gx > %.3gx',key,ratio,ratioLimit); %#ok<AGROW>
        elseif ratio > ratioLimit + 32*eps(max([1,b,c]))
            warnings(end+1,1) = sprintf('%s %.3gx > %.3gx',key,ratio,ratioLimit); %#ok<AGROW>
        end
    else
        ratios.(key) = NaN; limits.(key) = ratioLimit;
        if cok && (~bok || b <= 0)
            warnings(end+1,1) = sprintf('%s ratio unavailable (base is zero or unmeasured)',key); %#ok<AGROW>
        elseif ~cok
            warnings(end+1,1) = sprintf('%s is unmeasured',key); %#ok<AGROW>
        end
    end
end

[aspect,aspectMeasured] = scalarMetric(candidate,'aspectRatio');
limits.aspectRatio = aspectLimit;
if aspectMeasured
    ratios.aspectRatio = aspect;
    if aspect > aspectLimit + 32*eps(max([1,aspect]))
        if hard
            violations(end+1,1) = sprintf('aspectRatio %.3gx > %.3g',aspect,aspectLimit); %#ok<AGROW>
        else
            warnings(end+1,1) = sprintf('aspectRatio %.3gx > %.3g',aspect,aspectLimit); %#ok<AGROW>
        end
    end
else
    ratios.aspectRatio = NaN;
    warnings(end+1,1) = 'aspectRatio is unmeasured';
end

ok = isempty(violations);
if ok
    reason = 'compactness envelope passed';
elseif hard
    reason = ['envelope regression: ' strjoin(cellstr(violations),', ')];
else
    reason = ['compactness warning: ' strjoin(cellstr(violations),', ')];
end
report = struct('enabled',hard,'hard',hard,'ratioLimit',ratioLimit, ...
    'aspectLimit',aspectLimit,'ratios',ratios,'limits',limits, ...
    'warnings',{warnings},'violations',{violations},'ok',ok,'reason',reason);
end

function [value,ok] = scalarMetric(snapshot,name)
value = NaN; ok = false;
if ~isstruct(snapshot) || ~isscalar(snapshot) || ~isfield(snapshot,name), return; end
value = snapshot.(name);
ok = isnumeric(value) && isscalar(value) && isreal(value) && isfinite(value) && value >= 0;
if ~ok, value = NaN; end
end
