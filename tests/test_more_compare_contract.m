function test_more_compare_contract()
%TEST_MORE_COMPARE_CONTRACT Skeleton evidence must remain explicitly unverified.
root = string(tempname); cleanup = onCleanup(@()rmdirQuiet(root));
manifest = compare_more_snj(root,'skeleton',["slrgex_fuelsys","slrgex_f14"]);
assert(strcmp(manifest.status,'UNVERIFIED'));
assert(isfile(fullfile(root,'manifest.json')));
for name = ["slrgex_fuelsys","slrgex_f14"]
    d=fullfile(root,'cases',name);
    assert(isfile(fullfile(d,'input.json')) && isfile(fullfile(d,'more.json')) && isfile(fullfile(d,'simunanju.json')));
    m=jsondecode(fileread(fullfile(d,'more.json')));
    assert(strcmp(m.status,'UNVERIFIED') && contains(m.failure,'not implemented'));
end
fprintf('test_more_compare_contract: all assertions passed\n');
end
function rmdirQuiet(path)
if isfolder(path), rmdir(path,'s'); end
end
