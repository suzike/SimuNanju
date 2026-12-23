function test_unmeasured_metrics_gate()
%TEST_UNMEASURED_METRICS_GATE Unknown measurements cannot be released as zero.
partial = struct('measurementStatus','partial','hasUnmeasuredMetrics',true, ...
    'measuredRenderedBoxes',false,'numSelfCrossingFeedbackLoops',NaN, ...
    'unsupported',struct('name','label','reason','proxy only'));
[ok,reason,report] = simunanju.metrics.measurementGate(partial);
assert(~ok && startsWith(reason,'UNVERIFIED:'));
assert(strcmp(report.status,'UNVERIFIED') && numel(report.reasons) >= 3);

complete = struct('measurementStatus','complete','hasUnmeasuredMetrics',false, ...
    'measuredRenderedBoxes',true,'numSelfCrossingFeedbackLoops',0, ...
    'unsupported',struct.empty(0,1));
[ok,reason,report] = simunanju.metrics.measurementGate(complete);
assert(ok && strcmp(reason,'PASS') && strcmp(report.status,'PASS'));

% A caller may deliberately omit feedback-cycle measurement only when its
% contract explicitly disables that requirement.
partial = rmfield(partial,{'unsupported'});
partial.measurementStatus = 'complete';
partial.hasUnmeasuredMetrics = false;
partial.measuredRenderedBoxes = true;
[ok,~,~] = simunanju.metrics.measurementGate(partial,'RequireFeedbackCycles',false);
assert(ok);

fprintf('test_unmeasured_metrics_gate: all assertions passed\n');
end
