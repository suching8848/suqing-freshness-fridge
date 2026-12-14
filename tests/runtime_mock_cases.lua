local C=SuQingFreshnessFridge
local R=C.Runtime
local assertions,cases,failures=0,0,0
local function check(value,label)
    assertions=assertions+1
    if not value then error(label or "assertion failed") end
end
local function equal(actual,expected,label)
    assertions=assertions+1
    if actual~=expected then error((label or "not equal")..": "..tostring(actual).." ~= "..tostring(expected)) end
end
local function near(actual,expected,label)
    assertions=assertions+1
    if math.abs(actual-expected)>0.00001 then error((label or "not near")..": "..tostring(actual).." ~= "..tostring(expected)) end
end
local function case(name,fn)
    cases=cases+1
    Mock.reset()
    local ok,why=pcall(fn)
    if not ok then failures=failures+1;print("FAIL "..name..": "..tostring(why)) end
end
local function setup(age,fresh,rotten)
    local object=Mock.fridge()
    local food=Mock.food(object.container,age,fresh,rotten)
    return object,food
end
local function settle(food,object,time,continuous,powered)
    Mock.clock=time
    return C.SettleFood(food,object,time,{continuous=continuous==true,powered=powered~=false})
end
local function prime(food,object)
    return settle(food,object,Mock.clock,false,true)
end
local function mockLiveWire()
    local appliances={
        saved=function(target) return target:getModData().LiveWireCircuit end,
        apply=function(target,circuit,off)
            local container=target.container
            local wanted=off and "none" or circuit.types["0"]
            if container.type~=wanted then
                for n=0,container.items:size()-1 do Mock.nativeAge(container.items:get(n)) end
                container.type=wanted
            end
            circuit.cut=off
            return true
        end,
    }
    LiveWire={VERSION="1.7.2",Appliances=appliances}
    return appliances
end
local function cutEquipmentCircuit(object)
    if not LiveWire then mockLiveWire() end
    local circuit={v=1,kind="fridge",cut=true,types={["0"]="fridge"}}
    object.md.LiveWireCircuit=circuit
    object.container.type="none"
    return circuit
end

case("sandbox defaults and limits",function()
    local cfg=C.Config()
    equal(cfg.capacity,200);equal(cfg.restoreHours,10);check(cfg.enabled);check(cfg.allowRotten)
    SandboxVars.SuQingFreshnessFridge.Capacity=49;equal(C.Config().capacity,50)
    SandboxVars.SuQingFreshnessFridge.Capacity=10001;equal(C.Config().capacity,10000)
    SandboxVars.SuQingFreshnessFridge.Capacity=355.9;equal(C.Config().capacity,355)
    SandboxVars.SuQingFreshnessFridge.Capacity="600";equal(C.Config().capacity,200)
    SandboxVars.SuQingFreshnessFridge.Capacity=0/0;equal(C.Config().capacity,200)
end)

case("capacity changes preserve container and contents",function()
    local object,food=setup()
    local container=object.container
    SandboxVars.SuQingFreshnessFridge.Capacity=1000
    check(C.RefreshCapacity(object));equal(object.container,container);equal(container:getCapacity(),1000)
    equal(container.items:get(0),food)
    SandboxVars.SuQingFreshnessFridge.Capacity=50
    check(C.RefreshCapacity(object));equal(container:getCapacity(),50);equal(container.items:size(),1)
end)

case("only exact four independent sprites are recognized",function()
    for index=0,3 do check(C.IsFridge(Mock.fridge(C.spritePrefix..index))) end
    check(not C.IsFridge(Mock.fridge(C.spritePrefix..4)))
    check(not C.IsFridge(Mock.fridge("appliances_refrigeration_01_25")))
    check(not C.IsFridge({}))
end)

case("wrong container type and dual compartment are rejected",function()
    local object=Mock.fridge();object.container.type="freezer"
    equal(C.Container(object),nil)
    object.container.type="fridge";object.containerCount=2
    equal(C.Container(object),nil)
end)

case("Live Wire cut preserves only the exact fridge identity",function()
    local object=Mock.fridge()
    local container=object.container
    local circuit=cutEquipmentCircuit(object)
    equal(C.Container(object),container,"the same cut container is recognized")
    check(container:isPowered(),"the native square still reports electricity")
    check(not C.Powered(object,container),"the cut container cannot restore freshness")
    equal(container:getType(),"none","fridge lookup leaves physical refrigeration cut")
    equal(object.md.LiveWireCircuit,circuit,"the Live Wire receipt remains untouched")
    object.containerCount=2
    equal(C.Container(object),nil,"a second compartment is not accepted")
    object.containerCount=1
    object.spriteName="appliances_refrigeration_01_25"
    equal(C.Container(object),nil,"an ordinary fridge is not accepted")
    object.spriteName=C.spritePrefix.."0"
    circuit.types={["1"]="fridge"}
    equal(C.Container(object),nil,"the receipt must identify the actual slot")
    circuit.types={["0"]="freezer"}
    equal(C.Container(object),nil,"a freezer receipt is not accepted")
    circuit.types={["0"]="fridge"}
    circuit.cut=false
    equal(C.Container(object),nil,"an inactive receipt cannot vouch for none")
    circuit.cut=true
    circuit.v=2
    equal(C.Container(object),nil,"an unknown receipt version is not accepted")
    circuit.v=1
    LiveWire.VERSION="future"
    equal(C.Container(object),nil,"an unknown Live Wire API version is not accepted")
    LiveWire=nil
    equal(C.Container(object),nil,"a stale receipt without Live Wire is not accepted")
    container.type="fridge"
    check(C.Powered(object,container),"vanilla power still works without Live Wire")
end)

case("future object schema is retained without migration",function()
    local object=Mock.fridge()
    local record={schema=99,on=true,id="future",other="keep"}
    object.md[C.objectKey]=record
    equal(C.State(object),nil);equal(object.md[C.objectKey],record)
    equal(record.schema,99);equal(record.other,"keep");check(not C.RegisterObject(object))
end)

case("object identity and per fridge switch persist",function()
    local object=Mock.fridge()
    local record=C.State(object);local id=record.id
    record.on=false
    equal(C.State(object).id,id);equal(C.State(object).on,false)
end)

case("observed restoration follows each food fresh period",function()
    local object,food=setup(6,5,10)
    prime(food,object)
    local result=settle(food,object,100.2,true)
    near(result.elapsed,0.2);near(food.age,5.9)
    local other=Mock.food(object.container,6,10,20)
    prime(other,object);settle(other,object,100.4,true)
    near(other.age,5.8)
end)

case("restoration stops at zero",function()
    local object,food=setup(0.02,5,10)
    prime(food,object);settle(food,object,100.2,true)
    near(food.age,0)
    settle(food,object,100.4,true);near(food.age,0)
end)

case("duplicate settlement at same time cannot add credit",function()
    local object,food=setup(6)
    prime(food,object);settle(food,object,100.2,true)
    local age=food.age
    for _=1,10 do settle(food,object,100.2,true) end
    near(food.age,age)
end)

case("existing rotten food recovers gradually without full reset",function()
    local object,food=setup(15)
    prime(food,object);settle(food,object,100.2,true)
    near(food.age,14.9);check(food:isRotten())
end)

case("burnt food remains unchanged",function()
    local object,food=setup(15);food.burnt=true;food.lastAged=92
    local result=prime(food,object)
    check(not result.active);near(food.age,15);equal(food.lastAged,92)
end)

case("fertilized eggs are excluded",function()
    local object,food=setup(15);food.fertilized=true;food.lastAged=92
    local result=prime(food,object)
    check(not result.active);near(food.age,15);equal(food.lastAged,92)
end)

case("invalid or infinite food thresholds are excluded",function()
    local object,food=setup()
    food.fresh=0;check(not prime(food,object).active)
    food.fresh=1000000000;check(not prime(food,object).active)
    food.fresh=5;food.rotten=2;check(not prime(food,object).active)
    food.rotten=10;food.age=0/0;check(not prime(food,object).active)
end)

case("rotten option rejects existing rotten food",function()
    local object,food=setup(15);food.lastAged=92
    SandboxVars.SuQingFreshnessFridge.AllowRotten=false
    local result=prime(food,object)
    check(not result.active);near(food.age,15);equal(food.lastAged,92)
end)

case("master disabled preserves native aging responsibility",function()
    local object,food=setup(6);food.lastAged=92
    SandboxVars.SuQingFreshnessFridge.Enabled=false
    local result=prime(food,object)
    check(not result.active);near(food.age,6);equal(food.lastAged,92);equal(food.nativeCalls,0)
end)

case("unpowered fridge does not write lastAged",function()
    local object,food=setup(6);food.lastAged=92
    local result=settle(food,object,100,false,false)
    check(not result.active);near(food.age,6);equal(food.lastAged,92)
end)

case("per fridge switch disables only its own effect",function()
    local first,a=setup(6)
    local second,b=setup(6)
    C.State(first).on=false
    prime(a,first);prime(b,second)
    settle(a,first,100.2,true);settle(b,second,100.2,true)
    near(a.age,6);near(b.age,5.9)
end)

case("food inside a bag in fridge is not direct food",function()
    local object=Mock.fridge()
    local bag={kind="InventoryContainer"}
    local pocket=Mock.container(nil,"bag");pocket.bag=bag
    object.container:AddItem(bag)
    local food=Mock.food(pocket,6)
    check(not C.IsDirectFood(food,object))
    local result=prime(food,object)
    check(not result.active);near(food.age,6);equal(food.md[C.foodKey],nil)
end)

case("ordinary fridge never acquires freshness behavior",function()
    local object=Mock.fridge("appliances_refrigeration_01_25")
    local food=Mock.food(object.container,6)
    check(not C.RegisterObject(object));check(not prime(food,object).active)
    near(food.age,6);equal(food.md[C.foodKey],nil)
end)

case("future food schema is retained untouched",function()
    local object,food=setup(6)
    local record={schema=7,age=900,shield={logicalAge=900},custom=true}
    food.md[C.foodKey]=record;food.lastAged=92
    local result=prime(food,object)
    equal(result.reason,"unknown_schema");equal(food.md[C.foodKey],record)
    near(food.age,6);equal(food.lastAged,92);equal(food.nativeCalls,0)
    C.ClearFood(food);equal(food.md[C.foodKey],record)
end)

case("copied metadata with new object id cannot grant credit",function()
    local object,food=setup(6)
    prime(food,object);food.id=food.id+999
    local result=settle(food,object,100.2,true)
    near(result.elapsed,0);check(food.age>=6)
end)

case("item transformation cannot inherit credit",function()
    local object,food=setup(6)
    prime(food,object);food.fullType="OtherMod.DifferentFood"
    local result=settle(food,object,100.2,true)
    near(result.elapsed,0);check(food.age>=6)
end)

case("cooking state change creates a new accounting baseline",function()
    local object,food=setup(6)
    prime(food,object);food.cooked=true
    local result=settle(food,object,100.2,true)
    near(result.elapsed,0);check(food.age>=6)
end)

case("direct transfer between fridges cannot reuse old credit",function()
    local first,food=setup(6);local second=Mock.fridge()
    prime(food,first)
    first.container:Remove(food);second.container:AddItem(food)
    local result=settle(food,second,100.2,true)
    near(result.elapsed,0);check(food.age>=6)
end)

case("changed restore rate is not retroactive",function()
    local object,food=setup(6)
    prime(food,object)
    SandboxVars.SuQingFreshnessFridge.RestoreHours=1
    local result=settle(food,object,100.2,true)
    near(result.elapsed,0);check(food.age>=6)
end)

case("time reversal cannot restore food",function()
    local object,food=setup(6)
    prime(food,object)
    local result=settle(food,object,99,true)
    near(result.elapsed,0);near(food.age,6)
end)

case("large clock jump applies native catchup without freshness credit",function()
    local object,food=setup(6)
    prime(food,object)
    local result=settle(food,object,124,true)
    near(result.elapsed,0);near(food.age,6.2);equal(food.lastAged,124)
end)

case("unobserved initial claim cannot erase normal aging",function()
    local object,food=setup(6);food.lastAged=76
    local result=prime(food,object)
    near(result.elapsed,0);near(food.age,6.2);equal(food.lastAged,100);equal(food.nativeCalls,1)
end)

case("catchup crossing rotten threshold respects rotten option",function()
    local object,food=setup(9.9);food.lastAged=76
    SandboxVars.SuQingFreshnessFridge.AllowRotten=false
    local result=prime(food,object)
    check(not result.active);near(food.age,10.1)
end)

case("physical shield preserves real rotten state after restore",function()
    local object,food=setup(15)
    prime(food,object);check(C.ProtectFood(food,object,100))
    check(food.age<food.rotten);check(food.md[C.foodKey].shield~=nil)
    local ok,reason=C.RestoreFood(food)
    check(ok);equal(reason,"restored");near(food.age,15);check(food:isRotten())
    equal(food.md[C.foodKey].shield,nil)
end)

case("shield identity mismatch never overwrites transformed item",function()
    local object,food=setup(15)
    prime(food,object);C.ProtectFood(food,object,100)
    food.id=food.id+999;food.age=3
    local ok,reason=C.RestoreFood(food)
    check(not ok);equal(reason,"identity_changed");near(food.age,3)
    equal(food.md[C.foodKey].shield,nil)
end)

case("shield does not erase another mod explicit age edit",function()
    local object,food=setup(15)
    prime(food,object);C.ProtectFood(food,object,100)
    food.age=2
    local ok,reason=C.RestoreFood(food)
    check(not ok);equal(reason,"external_age_edit");near(food.age,2)
end)

case("uncorrupted fresh or stale food does not need a shield",function()
    local object,food=setup(6)
    prime(food,object);check(not C.ProtectFood(food,object,100))
    near(food.age,6);equal(food.md[C.foodKey].shield,nil)
end)

case("returning freshness preserves portions nutrition and hazards",function()
    local object,food=setup(15)
    local originalMD={value="preserve"};food.md.OtherMod=originalMD
    prime(food,object);C.ProtectFood(food,object,100);C.RestoreFood(food)
    settle(food,object,100.2,true)
    equal(food.portion,0.4);equal(food.calories,123);equal(food.poison,9);check(food.tainted)
    equal(food.cooked,false);equal(food.burnt,false);equal(food.md.OtherMod,originalMD)
end)

case("runtime starts with anchor but no historical credit",function()
    local object,food=setup(6);food.lastAged=76
    Mock.start(object)
    check(R.ready);near(food.age,6.2);equal(object.container.capacity,200)
end)

case("runtime continuous frames restore normalized food age",function()
    local object,food=setup(6)
    Mock.start(object)
    for _=1,10 do Mock.step(0.1) end
    near(food.age,5.5);check(R.ready)
end)

case("native rot deletion model is prevented during protected pass",function()
    local object,food=setup(15)
    Mock.start(object)
    Mock.step(0.1,{removeRotten=true})
    check(not food.deleted);equal(food.container,object.container)
    near(food.age,14.95);check(food:isRotten())
end)

case("pause restores stale guard and never leaves an active guard",function()
    local object,food=setup(15)
    Mock.start(object);emit("OnTickEvenPaused")
    check(C.FoodRecord(food).shield~=nil)
    Mock.paused=true;emit("OnTickEvenPaused")
    near(food.age,15);equal(C.FoodRecord(food).shield,nil)
    for _=1,5 do emit("OnTickEvenPaused") end
    near(food.age,15)
end)

case("OnPlayerUpdate restores guard before player timed actions",function()
    local object,food=setup(15)
    Mock.start(object);emit("OnTickEvenPaused")
    check(not food:isRotten())
    emit("OnPlayerUpdate",{})
    check(food:isRotten());near(food.age,15);equal(C.FoodRecord(food).shield,nil)
end)

case("save restores actual food age before serialization",function()
    local object,food=setup(15)
    Mock.start(object);emit("OnTickEvenPaused")
    emit("OnSave")
    near(food.age,15);equal(C.FoodRecord(food).shield,nil)
end)

case("missing post tick is recovered before the next frame",function()
    local object,food=setup(15)
    Mock.start(object);Mock.step(0.1,{post=false,player=false})
    check(food.age<10)
    emit("OnTickEvenPaused");emit("OnPlayerUpdate",{})
    check(food.age>=15);equal(C.FoodRecord(food).shield,nil)
end)

case("main menu clears transient state and restores real age",function()
    local object,food=setup(15)
    Mock.start(object);emit("OnTickEvenPaused")
    emit("OnMainMenuEnter")
    check(not R.ready);near(food.age,15);equal(C.FoodRecord(food).shield,nil)
    local objectCount,observedCount=0,0
    for _ in pairs(R.objects) do objectCount=objectCount+1 end
    for _ in pairs(R.observed) do observedCount=observedCount+1 end
    equal(objectCount,0);equal(observedCount,0)
end)

case("unloaded object cannot gain remote freshness credit",function()
    local object,food=setup(6)
    Mock.start(object);Mock.step(0.1)
    local before=food.age
    Mock.unload(object);Mock.clock=Mock.clock+24;emit("OnTickEvenPaused");emit("OnTick")
    equal(R.foods[food],nil);equal(R.objects[object],nil);near(food.age,before)
    Mock.reload(object);emit("LoadGridsquare",object.square);emit("OnTickEvenPaused");emit("OnTick")
    check(food.age>=before);check(food.nativeCalls>=2)
end)

case("foreign direct move is released at next pre frame",function()
    local object,food=setup(15)
    local outside=Mock.container(nil,"inventory")
    Mock.start(object);emit("OnTickEvenPaused")
    object.container:Remove(food);outside:AddItem(food)
    emit("OnTickEvenPaused")
    near(food.age,15);equal(food.md[C.foodKey],nil);equal(R.foods[food],nil)
end)

case("native transfer hook restores guard before leaving fridge",function()
    local object,food=setup(15);local outside=Mock.container(nil,"inventory")
    Mock.start(object);emit("OnTickEvenPaused")
    local result=ISTransferAction.transferItem({},nil,food,object.container,outside)
    equal(result,food);equal(food.container,outside);near(food.age,15)
    equal(food.md[C.foodKey],nil);equal(R.foods[food],nil)
end)

case("transferring to another fridge establishes a fresh baseline",function()
    local first,food=setup(6);local second=Mock.fridge()
    Mock.start(first);C.RegisterObject(second)
    Mock.step(0.1)
    local before=food.age
    ISTransferAction.transferItem({},nil,food,first.container,second.container)
    equal(food.container,second.container);near(food.age,before)
    equal(C.FoodRecord(food).fridgeId,C.State(second).id)
    Mock.step(0.1);near(food.age,before-0.05)
end)

case("transfer failure after mutation cannot retain a shield",function()
    local object,food=setup(15);local outside=Mock.container(nil,"inventory")
    Mock.start(object);emit("OnTickEvenPaused")
    local ok=pcall(ISTransferAction.transferItem,{failAfter=true},nil,food,object.container,outside)
    check(not ok);equal(food.container,outside);near(food.age,15)
    emit("OnTickEvenPaused")
    equal(food.md[C.foodKey],nil);equal(R.foods[food],nil)
end)

case("toggle restores shield and changes only one object",function()
    local object,food=setup(15);local other=Mock.fridge()
    Mock.start(object);C.RegisterObject(other);emit("OnTickEvenPaused")
    R.Toggle(object)
    near(food.age,15);check(not C.State(object).on);check(C.State(other).on)
    check(not C.FoodRecord(food).active);equal(C.FoodRecord(food).shield,nil)
end)

case("power interruption earns no credit until reanchored",function()
    local object,food=setup(6)
    Mock.start(object);Mock.step(0.1)
    local before=food.age
    object.container.powered=false;Mock.step(0.1)
    check(food.age>=before)
    object.container.powered=true;Mock.step(0.1)
    check(food.age>=before-0.05)
    local restoredStart=food.age;Mock.step(0.1)
    near(food.age,restoredStart-0.05)
end)

case("Live Wire physical cut and restore keep ordinary aging and freshness separate",function()
    local object,food=setup(6)
    local container=object.container
    Mock.start(object);Mock.step(0.1)
    local before,last=food.age,food.lastAged
    cutEquipmentCircuit(object)
    Mock.step(0.3,{native=false})
    check(R.objects[object],"the isolated fridge remains registered")
    equal(food:getContainer(),container,"the food remains in its original container")
    check(not C.FoodRecord(food).active,"grid power does not defeat a physical circuit cut")
    near(food.age,before);near(food.lastAged,last,"freshness does not consume the cut interval")
    R.Stop()
    Mock.start(object)
    check(R.objects[object],"a fridge loaded with its circuit cut registers normally")
    near(food.age,before);near(food.lastAged,last)
    food.nativeRate=1
    Mock.nativeAge(food)
    local warmed=food.age
    near(warmed,before+0.3/24,"the old warm service settles the interval once")
    container.type="fridge"
    object.md.LiveWireCircuit=nil
    emit("OnTick")
    check(C.FoodRecord(food).active,"restored service anchors freshness again")
    near(food.age,warmed,"restoring service cannot credit the earlier warm interval")
    Mock.step(0.1)
    near(food.age,warmed-0.05,"a new observed powered interval restores freshness")
end)

case("Live Wire settlement sees the real rotten state and discards continuity across both transitions",function()
    local object,food=setup(15)
    local appliances=mockLiveWire()
    local circuit={v=1,kind="fridge",cut=false,types={["0"]="fridge"}}
    object.md.LiveWireCircuit=circuit
    SandboxVars.DaysForRottenFoodRemoval=-1
    food.replaceOnRotten="Base.CompostBag"
    local apply=appliances.apply
    appliances.apply=function(target,record,off)
        if target.container.type~=(off and "none" or record.types["0"]) then
            equal(food.replaceOnRotten,"Base.CompostBag","old-service aging sees the original replacement")
            equal(C.FoodRecord(food).shield,nil,"temporary guard is gone before old-service aging")
        end
        return apply(target,record,off)
    end
    Mock.start(object)
    emit("OnTickEvenPaused")
    check(C.FoodRecord(food).shield,"test starts with a protective receipt")
    local observed=R.observed[food]
    check(appliances.apply(object,circuit,false),"unchanged service delegates to Live Wire")
    equal(R.observed[food],observed,"a no-op must not discard continuity")
    check(C.FoodRecord(food).shield,"a no-op leaves the valid guard alone")
    local calls=food.nativeCalls
    check(appliances.apply(object,circuit,true),"the original cut succeeds")
    equal(food.nativeCalls,calls+1,"cut delegates natural aging exactly once")
    food.nativeRate=1
    Mock.clock=Mock.clock+0.3
    check(appliances.apply(object,circuit,false),"the original restore succeeds")
    equal(food.nativeCalls,calls+2,"restore delegates natural aging exactly once")
    emit("OnTick")
    near(food.age,15+0.3/24,"a cut and restore between observations cannot grant freshness")
    check(not C.FoodRecord(food).active,"the transition pass cannot restart freshness")
    emit("OnTickEvenPaused")
    check(C.FoodRecord(food).active,"food reanchors on the next observation")
    near(food.age,15+0.3/24,"reanchoring does not credit the cut interval")
end)

case("Live Wire anchor and chunk callbacks restore guards only in their scope",function()
    local object,food=setup(15)
    local other,otherFood=setup(15)
    mockLiveWire()
    LiveWire.Config={tileRange=function() return 0 end,verticalRange=function() return 0 end}
    local anchor={x=object.square.x,y=object.square.y,z=object.square.z}
    local appliedState={inverter=true}
    LiveWire.Anchor={appliedState=appliedState,set=function(id,a,on)
        if appliedState[id]~=on then
            check(not C.FoodRecord(food).shield,"anchor settlement sees the real food state")
            check(C.FoodRecord(otherFood).shield,"out-of-range fridge is not touched")
        end
        appliedState[id]=on
        object.container.powered=on
        return "anchor result"
    end}
    LiveWire.FridgeCatchup={onLoadChunk=function(chunk)
        equal(chunk,object:getChunk(),"original catch-up receives the same chunk")
        check(not C.FoodRecord(food).shield,"history replay sees the real food state")
        check(C.FoodRecord(otherFood).shield,"an unrelated chunk is not touched")
        return 1
    end}
    Mock.start(object);C.RegisterObject(other)
    emit("OnTickEvenPaused")
    check(C.FoodRecord(food).shield and C.FoodRecord(otherFood).shield)
    equal(LiveWire.Anchor.set("inverter",anchor,true),"anchor result")
    check(C.FoodRecord(food).shield,"an unchanged anchor leaves the guard intact")
    equal(LiveWire.Anchor.set("inverter",anchor,false),"anchor result")
    LiveWire.Anchor.set("inverter",anchor,true)
    emit("OnTick");emit("OnTickEvenPaused")
    check(C.FoodRecord(food).shield and C.FoodRecord(otherFood).shield)
    equal(LiveWire.FridgeCatchup.onLoadChunk(object:getChunk()),1,"catch-up return is preserved")
end)

case("a split chunk load leaves original age and time for Live Wire history",function()
    mockLiveWire()
    LiveWire.Registry={ready=true,readOnly=false}
    local object,food,failCatchup
    local function replayChunk(chunk)
        equal(chunk,object:getChunk())
        near(food.age,6,"history sees the original pre-load age")
        near(food.lastAged,98,"freshness cannot consume history between chunk callbacks")
        if failCatchup then error("injected catch-up failure",0) end
        food.age=6.25
        food.lastAged=Mock.clock
        return 1
    end
    LiveWire.FridgeCatchup={onLoadChunk=replayChunk}
    Mock.start()
    object,food=setup(6)
    food.lastAged=98
    emit("LoadGridsquare",object.square)
    Mock.step(0.1,{native=false})
    near(food.lastAged,98)
    equal(C.FoodRecord(food),nil,"a pending chunk load has no freshness accounting")
    equal(LiveWire.FridgeCatchup.onLoadChunk(object:getChunk()),1)
    emit("OnTick")
    near(food.age,6.25,"original history results survive the transition pass")
    Mock.step(0.1,{native=false})
    check(C.FoodRecord(food).active,"freshness resumes after catch-up")
    near(food.age,6.20,"only newly observed time gets restoration credit")

    object,food=setup(6)
    food.lastAged=98
    failCatchup=true
    emit("LoadGridsquare",object.square)
    Mock.step(0.1,{native=false})
    near(food.lastAged,98)
    local ok,reason=pcall(LiveWire.FridgeCatchup.onLoadChunk,object:getChunk())
    equal(ok,false);equal(reason,"injected catch-up failure","upstream callback error is preserved")
    Mock.step(0.1,{native=false})
    check(C.FoodRecord(food).active,"a failed callback releases the pending chunk")
    check(food.lastAged>98,"vanilla anchoring can settle if Live Wire fails")

    local abandoned=setup(6)
    emit("LoadGridsquare",abandoned.square)
    equal(R.pendingLoads[abandoned],abandoned:getChunk(),"the streamed object is pending")
    Mock.unload(abandoned)
    Mock.step(0.1,{native=false})
    equal(R.pendingLoads[abandoned],nil,"an abandoned load clears the pending chunk without a callback")
    equal(R.objects[abandoned],nil,"the unloaded object is no longer registered")
end)

case("guarded exception restores all shields and fails closed",function()
    local object,food=setup(15)
    Mock.start(object);emit("OnTickEvenPaused")
    object.container.getItems=function() error("injected container enumeration error") end
    emit("OnTickEvenPaused")
    check(not R.ready);near(food.age,15);equal(C.FoodRecord(food).shield,nil)
end)

case("prestart loaded square queue discovers fridge",function()
    local object,food=setup(6)
    emit("LoadGridsquare",object.square)
    emit("OnGameStart")
    check(R.ready);check(R.objects[object]);equal(R.foods[food],object)
end)

case("persisted interrupted guard is restored at startup",function()
    local object,food=setup(15)
    prime(food,object);C.ProtectFood(food,object,100)
    R.Stop()
    -- Simulate a serialized object carrying its recovery receipt, without using a save file.
    C.FoodRecord(food).shield={id=tostring(food.id),fullType=food.fullType,logicalAge=15,physicalAge=9.999,time=100}
    food.age=9.999
    Mock.start(object)
    near(food.age,15);equal(C.FoodRecord(food).shield,nil)
end)

case("new session cannot trust old timestamps for credit",function()
    local object,food=setup(6)
    Mock.start(object);Mock.step(0.1)
    local before=food.age
    R.Stop();Mock.clock=Mock.clock+24
    Mock.start(object)
    check(food.age>=before);near(food.age,before+0.2)
end)

case("runtime clock discontinuity cannot award huge credit",function()
    local object,food=setup(6)
    Mock.start(object);Mock.step(24)
    check(food.age>=6);check(food.age<7)
end)

case("sub float32 ULP restoration accumulates on very old food",function()
    local object,food=setup(100000)
    food.float32=true
    prime(food,object)
    for pass=1,3600 do settle(food,object,100+pass/3600,true) end
    near(food.age,99999.5)
    near(C.FoodRecord(food).logicalAge,99999.5)
end)

case("float32 shield cycles preserve the fractional restoration ledger",function()
    local object,food=setup(100000)
    food.float32=true
    Mock.start(object)
    for _=1,360 do Mock.step(1/3600) end
    check(math.abs(food.age-99999.95)<0.005)
    check(math.abs(C.FoodRecord(food).logicalAge-99999.95)<0.0001)
end)

case("disabled native removal needs no age shield or replacement writes",function()
    SandboxVars.DaysForRottenFoodRemoval=-1
    local object,food=setup(15)
    prime(food,object)
    check(not C.ProtectFood(food,object,100));near(food.age,15);check(food:isRotten())
    equal(C.FoodRecord(food).shield,nil);equal(food:getReplaceOnRotten(),nil)
    food:setReplaceOnRotten("")
    check(not C.ProtectFood(food,object,100));near(food.age,15);check(food:isRotten())
end)

case("all visible frame phases keep rotten food rotten with removal disabled",function()
    SandboxVars.DaysForRottenFoodRemoval=-1
    local object,food=setup(15)
    Mock.start(object)
    for _=1,30 do
        emit("OnTickEvenPaused")
        check(food:isRotten());equal(C.FoodRecord(food).shield,nil)
        Mock.nativeAge(food)
        check(food:isRotten())
        Mock.clock=Mock.clock+1/3600
        emit("OnPlayerUpdate",{})
        check(food:isRotten())
        emit("OnTick")
        check(food:isRotten())
    end
    check(food.age<15);check(food.age>14)
end)

case("replacement-only guard keeps real age despite delayed callbacks",function()
    SandboxVars.DaysForRottenFoodRemoval=-1
    local object,food=setup(15)
    food:setReplaceOnRotten("RottenReplacement")
    Mock.start(object);emit("OnTickEvenPaused")
    near(food.age,15);check(food:isRotten());equal(food:getReplaceOnRotten(),"")
    equal(C.FoodRecord(food).shield.mode,"replacement")
    for _=1,8 do
        Mock.clock=Mock.clock+1/3600
        Mock.nativeAge(food)
        check(food:isRotten());equal(food:getReplaceOnRotten(),"")
    end
    local before=food.age
    emit("OnPlayerUpdate",{})
    near(food.age,before);equal(food:getReplaceOnRotten(),"RottenReplacement")
    equal(C.FoodRecord(food).shield,nil)
end)

case("external age edit cannot strand a replacement-only guard",function()
    SandboxVars.DaysForRottenFoodRemoval=-1
    local object,food=setup(15);food:setReplaceOnRotten("RottenReplacement")
    prime(food,object);check(C.ProtectFood(food,object,100))
    food:setAge(3)
    local ok,reason=C.RestoreFood(food)
    check(ok);equal(reason,"restored");near(food.age,3)
    equal(food:getReplaceOnRotten(),"RottenReplacement");equal(C.FoodRecord(food).shield,nil)
end)

case("external replacement edit is not overwritten",function()
    SandboxVars.DaysForRottenFoodRemoval=-1
    local object,food=setup(15);food:setReplaceOnRotten("OldReplacement")
    prime(food,object);check(C.ProtectFood(food,object,100))
    food:setReplaceOnRotten("OtherModReplacement")
    local ok,reason=C.RestoreFood(food)
    check(not ok);equal(reason,"external_replacement_edit")
    equal(food:getReplaceOnRotten(),"OtherModReplacement");near(food.age,15)
end)

case("replacement-only guard restores before save and transfer",function()
    SandboxVars.DaysForRottenFoodRemoval=-1
    local object,food=setup(15);food:setReplaceOnRotten("RottenReplacement")
    Mock.start(object);emit("OnTickEvenPaused");emit("OnSave")
    near(food.age,15);equal(food:getReplaceOnRotten(),"RottenReplacement")
    emit("OnTickEvenPaused")
    local outside=Mock.container(nil,"inventory")
    ISTransferAction.transferItem({},nil,food,object.container,outside)
    equal(food:getReplaceOnRotten(),"RottenReplacement");near(food.age,15)
    equal(C.FoodRecord(food),nil);equal(food.container,outside)
end)

case("replacement-only guard restores on toggle and power loss",function()
    SandboxVars.DaysForRottenFoodRemoval=-1
    local object,food=setup(15);food:setReplaceOnRotten("RottenReplacement")
    Mock.start(object);emit("OnTickEvenPaused");R.Toggle(object)
    equal(food:getReplaceOnRotten(),"RottenReplacement");near(food.age,15)
    check(not C.FoodRecord(food).active)
    R.Toggle(object);emit("OnTickEvenPaused")
    equal(food:getReplaceOnRotten(),"")
    object.container.powered=false;emit("OnTickEvenPaused")
    equal(food:getReplaceOnRotten(),"RottenReplacement");near(food.age,15)
    check(not C.FoodRecord(food).active)
end)

case("known enabled native removal retains existing protective path",function()
    SandboxVars.DaysForRottenFoodRemoval=0
    local object,food=setup(15)
    prime(food,object);check(C.ProtectFood(food,object,100))
    check(food.age<10);equal(C.FoodRecord(food).shield.mode,nil)
    check(C.RestoreFood(food));near(food.age,15)
end)

local function measureSteadyTick(count)
    Mock.reset()
    SandboxVars.DaysForRottenFoodRemoval = -1
    local object = Mock.fridge()
    local foods = {}
    for i = 1, count do
        foods[i] = Mock.food(object.container, i % 2 == 0 and 6 or 15)
    end
    Mock.start(object)
    Mock.step(0.1)

    local configReads, containerReads, restoreCalls = 0, 0, 0
    local ageWrites, lastAgedWrites, preReplaced = 0, 0, 0
    local records = {}
    for i, food in ipairs(foods) do
        records[i] = C.FoodRecord(food)
        local setAge, setLastAged = food.setAge, food.setLastAged
        food.setAge = function(self, value)
            ageWrites = ageWrites + 1
            return setAge(self, value)
        end
        food.setLastAged = function(self, value)
            lastAgedWrites = lastAgedWrites + 1
            return setLastAged(self, value)
        end
    end
    local config, restore, getContainer = C.Config, C.RestoreFood, object.getContainer
    C.Config = function(...)
        configReads = configReads + 1
        return config(...)
    end
    C.RestoreFood = function(...)
        restoreCalls = restoreCalls + 1
        return restore(...)
    end
    object.getContainer = function(self)
        containerReads = containerReads + 1
        return getContainer(self)
    end

    emit("OnTickEvenPaused")
    local preAgeWrites, preLastAgedWrites = ageWrites, lastAgedWrites
    for i, food in ipairs(foods) do
        if records[i] ~= C.FoodRecord(food) then preReplaced = preReplaced + 1 end
        Mock.nativeAge(food)
    end
    Mock.clock = Mock.clock + 0.1
    emit("OnPlayerUpdate", {})
    emit("OnTick")
    C.Config, C.RestoreFood, object.getContainer = config, restore, getContainer

    print("FRIDGE_TICK_OPS foods="..count.." config="..configReads.." container="..containerReads
        .." restore="..restoreCalls.." preAge="..preAgeWrites.." preLastAged="..preLastAgedWrites
        .." preReplaced="..preReplaced.." age="..ageWrites.." lastAged="..lastAgedWrites)
    check(R.ready, "loaded fridge remains running")
    for i, food in ipairs(foods) do
        near(food.age, i % 2 == 0 and 5.9 or 14.9)
        equal(C.FoodRecord(food).time, Mock.clock, "advancing clock is recorded")
    end
    return {config=configReads, container=containerReads, preWrites=preAgeWrites+preLastAgedWrites,
        preReplaced=preReplaced, age=ageWrites, lastAged=lastAgedWrites, count=count}
end

case("steady fridge validates shared state once per phase without no-op writes",function()
    local low, medium, high = measureSteadyTick(32), measureSteadyTick(64), measureSteadyTick(128)
    for _, sample in ipairs({low, medium, high}) do
        equal(sample.preWrites, 0, "unchanged pre phase must not write native fields")
        equal(sample.preReplaced, 0, "unchanged pre phase must retain the same receipt")
        equal(sample.age, sample.count, "the advancing phase still writes each changed age once")
        equal(sample.lastAged, sample.count, "the advancing phase still stamps each changed time once")
        check(sample.config <= 8, "configuration validation is per fridge and phase")
        check(sample.container <= 8, "native container lookup is per fridge and phase")
    end
end)

case("fully restored food advances its clock without rewriting zero age",function()
    SandboxVars.DaysForRottenFoodRemoval = -1
    local object, food = setup(0)
    Mock.start(object)
    Mock.step(0.1)
    local ageWrites, setAge = 0, food.setAge
    food.setAge = function(self, value)
        ageWrites = ageWrites + 1
        return setAge(self, value)
    end
    Mock.step(0.1)
    near(food.age, 0)
    equal(ageWrites, 0, "fully restored food needs no native Age write")
    equal(food.lastAged, Mock.clock, "native timestamp still advances")
    equal(C.FoodRecord(food).time, Mock.clock, "receipt timestamp still advances")
end)

case("same-clock pre phase still protects and restores actual food across callbacks",function()
    SandboxVars.DaysForRottenFoodRemoval = 0
    local object, food = setup(15)
    Mock.start(object)
    for _ = 1, 4 do
        emit("OnTickEvenPaused")
        check(C.FoodRecord(food).shield, "normal pre phase arms the native guard")
        check(food.age < food.rotten, "native processing sees protected age")
        emit("OnPlayerUpdate", {})
        near(food.age, 15, "player callback sees true age")
        equal(C.FoodRecord(food).shield, nil, "guard is restored even without clock advancement")
        emit("OnTick")
        near(food.age, 15, "same-clock post phase does not credit restoration")
    end
end)

case("native anchoring can synchronously move foods without skipping the remaining item",function()
    SandboxVars.DaysForRottenFoodRemoval = -1
    local object, first = setup(6)
    local moved = Mock.food(object.container, 6)
    local remains = Mock.food(object.container, 6)
    local list = object.container.items
    local get = list.get
    list.get = function(self, index)
        if index < 0 or index >= self:size() then error("container index out of bounds") end
        return get(self, index)
    end
    Mock.start(object)
    Mock.step(0.1)

    local outside = Mock.container(nil, "inventory")
    local movedStamp, movedAge = moved.lastAged, moved.age
    local updateAge = first.updateAge
    local moves = 0
    first.updateAge = function(self)
        updateAge(self)
        object.container:Remove(self)
        outside:AddItem(self)
        object.container:Remove(moved)
        outside:AddItem(moved)
        moves = moves + 1
        emit("OnContainerUpdate", self)
    end
    first.cooked = true
    Mock.clock = Mock.clock + 0.1
    emit("OnTickEvenPaused")

    equal(moves, 1, "native anchoring dispatched a synchronous move")
    check(R.ready, "the shrinking native list must not fail the whole runtime")
    equal(first.container, outside)
    equal(C.FoodRecord(first), nil, "moved current item must not get a fridge receipt")
    equal(moved.container, outside)
    near(moved.age, movedAge)
    equal(moved.lastAged, movedStamp, "moved later item must not be stamped")
    near(remains.age, 5.9, "shifted remaining item must be settled")
    equal(R.foods[remains], object, "shifted remaining item keeps its owner")
    emit("OnTick")
    emit("OnTickEvenPaused")
    equal(C.FoodRecord(moved), nil, "moved later item releases any stale receipt")
end)

case("native anchoring observes a same-phase Live Wire cut and restore",function()
    local object, first=setup(6)
    local other=Mock.food(object.container,6)
    local appliances=mockLiveWire()
    local circuit={v=1,kind="fridge",cut=false,types={["0"]="fridge"}}
    object.md.LiveWireCircuit=circuit
    Mock.start(object)
    Mock.step(0.1)

    local updateAge=first.updateAge
    local edges=0
    first.updateAge=function(self)
        updateAge(self)
        appliances.apply(object,circuit,true)
        appliances.apply(object,circuit,false)
        edges=edges+2
    end
    first.cooked=true
    Mock.clock=Mock.clock+0.1
    emit("OnTickEvenPaused")
    equal(edges,2,"native anchor reentered both power boundaries")
    equal(object.container.type,"fridge","power was restored before the anchor returned")
    check(not C.FoodRecord(first).active,"the current food cannot claim coverage across the cut")
    check(not C.FoodRecord(other).active,"later food cannot reuse the cached power proof")
    check(R.ready,"power changes do not disable the runtime")
end)

print("RUNTIME_MODEL cases="..cases.." assertions="..assertions.." failures="..failures)
if failures>0 then error("runtime regression failures: "..failures) end
return "RUNTIME_MODEL PASS"
