function [ok, reason, report] = measurementGate(snapshot, opts)
%MEASUREMENTGATE Classify whether a layout snapshot is complete enough for release.
%   This gate is intentionally separate from qualityGate. A layout may satisfy
%   geometric comparisons while still lacking rendered-text or feedback-cycle
%   measurements. Such a snapshot is UNVERIFIED until those measurements exist.
arguments
    snapshot (1,1) struct
    opts.RequireRenderedText (1,1) logical = true
    opts.RequireFeedbackCycles (1,1) logical = true
end

reasons = strings(0,1);
status = "unknown";
if isfield(snapshot,'measurementStatus') && ((ischar(snapshot.measurementStatus) && ...
        isrow(snapshot.measurementStatus)) || ...
        (isstring(snapshot.measurementStatus) && isscalar(snapshot.measurementStatus)))
    status = string(snapshot.measurementStatus);
else
    reasons(end+1,1) = "measurementStatus is missing or invalid"; %#ok<AGROW>
end
if isfield(snapshot,'hasUnmeasuredMetrics')
    flag = snapshot.hasUnmeasuredMetrics;
    validFlag = (islogical(flag) || isnumeric(flag)) && isscalar(flag) && ...
        isreal(flag) && isfinite(double(flag)) && ismember(double(flag),[0 1]);
    if ~validFlag
        reasons(end+1,1) = "hasUnmeasuredMetrics is invalid"; %#ok<AGROW>
    elseif logical(flag)
        reasons(end+1,1) = "snapshot declares unmeasured metrics"; %#ok<AGROW>
    end
else
    reasons(end+1,1) = "hasUnmeasuredMetrics is missing"; %#ok<AGROW>
end
if opts.RequireRenderedText
    flag = false;
    if ~isfield(snapshot,'measuredRenderedBoxes')
        validRenderedFlag = false;
    else
        flag = snapshot.measuredRenderedBoxes;
        validRenderedFlag = (islogical(flag) || isnumeric(flag)) && isscalar(flag) && ...
            isreal(flag) && isfinite(double(flag)) && ismember(double(flag),[0 1]);
    end
    if ~validRenderedFlag || ~logical(flag)
        reasons(end+1,1) = "rendered text boxes are not measured"; %#ok<AGROW>
    end
end
if opts.RequireFeedbackCycles
    if ~isfield(snapshot,'numSelfCrossingFeedbackLoops') || ...
            ~isnumeric(snapshot.numSelfCrossingFeedbackLoops) || ...
            ~isscalar(snapshot.numSelfCrossingFeedbackLoops) || ...
            ~isreal(snapshot.numSelfCrossingFeedbackLoops) || ...
            ~isfinite(snapshot.numSelfCrossingFeedbackLoops) || ...
            snapshot.numSelfCrossingFeedbackLoops < 0
        reasons(end+1,1) = "feedback self-crossing count is unmeasured or invalid"; %#ok<AGROW>
    end
end
if isfield(snapshot,'unsupported') && ~isempty(snapshot.unsupported)
    reasons(end+1,1) = "snapshot contains unsupported measurements"; %#ok<AGROW>
end
if status ~= "complete"
    reasons(end+1,1) = "measurementStatus is not complete"; %#ok<AGROW>
end
ok = isempty(reasons);
if ok
    reason = "PASS";
else
    reason = "UNVERIFIED: " + strjoin(reasons, "; " );
end
report = struct('status',char(ternary(ok,"PASS","UNVERIFIED")), ...
    'measurementStatus',char(status),'reasons',{cellstr(reasons)}, ...
    'requireRenderedText',opts.RequireRenderedText, ...
    'requireFeedbackCycles',opts.RequireFeedbackCycles);
end

function out = ternary(condition, yes, no)
if condition, out = yes; else, out = no; end
end
