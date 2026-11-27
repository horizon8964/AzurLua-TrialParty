local api={}
function api.classify(live,original,target,sameObject)
    if live==target and sameObject then return 'stable' end
    if live==original then return 'source_sync' end
    return 'data_changed'
end
return api
