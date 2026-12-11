local VERSION = "2.8.8"

local letters = {"A","B","C","D","E","F","G","H","I","J","K","L","M","N","O","P","Q","R","S","T","U","V","W","X","Y","Z"}
local userCooldowns = {}
local userCooldownTokens = {}
local currentQuestion
local questionAnsweredBy
local quizRunning = false
local HttpService = game:GetService("HttpService")
local players = game:GetService("Players")
local localPlayer = players.LocalPlayer
local STARry_TELEMETRY_URL = "https://starry-script-gateway.astrakofi.workers.dev/library/starry-telemetry.luau"
local Telemetry
local starryBlacklistBlocked = false
local telemetryLoaded, telemetryError = pcall(function()
    local moduleSource = game:HttpGet(STARry_TELEMETRY_URL, true)
    local moduleFactory = loadstring(moduleSource)
    assert(type(moduleFactory) == "function", "Telemetry module did not compile")
    local TelemetryModule = moduleFactory()
    Telemetry = TelemetryModule.new("quizbot.luau", VERSION)
end)
if not telemetryLoaded then
    warn("[Kofi QuizBot] Starry verification unavailable; refusing to start:", tostring(telemetryError))
    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification", {
            Title = "Starry Verification Failed",
            Text = "Could not verify Starry's blacklist. Please try again later.",
            Duration = 8,
        })
    end)
    return
end

local initialBlacklistAllowed, initialBlacklistStatus = Telemetry:CheckBlacklist()
if not initialBlacklistAllowed then
    warn("[Kofi QuizBot] Startup blocked by Starry verification:", tostring(initialBlacklistStatus))
    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification", {
            Title = initialBlacklistStatus == "verification_unavailable" and "Starry Verification Failed" or "Starry Access Restricted",
            Text = initialBlacklistStatus == "verification_unavailable"
                and "Could not verify Starry's blacklist. Please try again later."
                or "This game or account is not permitted to use this Starry script.",
            Duration = 8,
        })
    end)
    return
end
local blockedPlayers = {}
local whiteListedplayers = {}
local mode = "Quiz"
local answeredCorrectly = {}
local submittedAnswer = {}
local quizAttemptRecords = {}
local awaitingAnswer = false
local quizPaused = false
local skipCurrentQuestion = false
local selectedCategory
local handleChatCommand
local gameConfig = { admins = {}, commands = {}, blacklisted_user_ids = {} }
local gameBlacklist = {}
local questionPoints = 1
local timeSinceLastMessage = tick()
local placeId = game.PlaceId
local replicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local textChatService = game:GetService("TextChatService")
local quizCooldown = false
local answerOptionsSaid = 0 -- how many answer options have been said (0 = none, 1 = a, 2 = b, etc.). Prevents users from spamming letters before they even know what the corresponding answer option is
local minMessageCooldown = 2.3 -- how much you need to wait to send another message to avoid ratelimit
local whiteListEnabled = false
local ContextActionService = game:GetService("ContextActionService")
local UserInputService = game:GetService("UserInputService")

local settings = {
    questionTimeout = 10,
    userCooldown = 5,
    sendLeaderBoardAfterQuestions = 0, -- only send quiz LB at end of quiz by default
    automaticLeaderboards = true,
    automaticCurrentQuizLeaderboard = false,
    automaticServerQuizLeaderboard = true,
    signStatus = true, -- Booth game: update sign text with relevant question text and timer
    boothStatus = true, -- Booth game: also update your booth's text
    boothGameFullMode = false, -- Booth game: use the sign/booth for all text, including answer options
    boothGameSuppressNotifs = true, -- Booth game: suppress push notifications while a quiz is running
    romanNumbers = false, -- Booth game: use roman numerals to minimize filtering
    disableChat = false, -- Booth game: communicate exclusively through sign/booth
    autoplay = false,
    repeatTagged = true,
    sendDetailedCategorylist = false, -- off by default since sending it this way tends to trigger the filter. Blame Roblox
    removeLeavingPlayersFromLB = true,
}

local numberMap = {
    {1000, 'M'},
    {900, 'CM'},
    {500, 'D'},
    {400, 'CD'},
    {100, 'C'},
    {90, 'XC'},
    {50, 'L'},
    {40, 'XL'},
    {10, 'X'},
    {9, 'IX'},
    {5, 'V'},
    {4, 'IV'},
    {1, 'I'}
}

function intToRoman(num)
    local roman = ""
    while num > 0 do
        for _, v in pairs(numberMap)do
            local romanChar = v[2]
            local int = v[1]
            while num >= int do
                roman = roman..romanChar
                num = num - int
            end
        end
    end
    return roman
end

local function Chat(msg, force)
    if settings.disableChat and not force then
        return
    end

    -- TextChatService channels vary between experiences. Prefer RBXGeneral,
    -- then use another available channel instead of indexing a missing child.
    local channels = textChatService:FindFirstChild("TextChannels")
    local generalChannel = channels and channels:FindFirstChild("RBXGeneral")
    if generalChannel and generalChannel:IsA("TextChannel") then
        local success, err = pcall(function()
            generalChannel:SendAsync(tostring(msg))
        end)
        if not success then
            warn("quizbot chat error | " .. tostring(err))
        end
        return
    end

    if channels then
        for _, channel in ipairs(channels:GetChildren()) do
            if channel:IsA("TextChannel") then
                local success, err = pcall(function()
                    channel:SendAsync(tostring(msg))
                end)
                if not success then
                    warn("quizbot chat error | " .. tostring(err))
                end
                return
            end
        end
    end

    -- Compatibility fallback for experiences still using legacy chat.
    local legacyEvents = replicatedStorage:FindFirstChild("DefaultChatSystemChatEvents")
    local sayMessageRequest = legacyEvents and legacyEvents:FindFirstChild("SayMessageRequest")
    if sayMessageRequest then
        local success, err = pcall(function()
            sayMessageRequest:FireServer(tostring(msg), "All")
        end)
        if not success then
            warn("quizbot legacy chat error | " .. tostring(err))
        end
    else
        warn("quizbot chat error | No usable chat channel was found")
    end
end

local function shuffle(tbl) -- Table shuffle function by sleitnick
    local rng = Random.new()
    for i = #tbl, 2, -1 do
        local j = rng:NextInteger(1, i)
        tbl[i], tbl[j] = tbl[j], tbl[i]
    end
    return tbl
end

local function sortAlphabetically(a, b)
    return string.lower(a) < string.lower(b)
end

local function roundNumber(num, numDecimalPlaces)
    return tonumber(string.format("%." .. (numDecimalPlaces or 0) .. "f", num))
end

-- callback value of configTable needs to be a bindable function
local notifyBindable = Instance.new("BindableFunction")
local function notify(title: string, text: string, configTable: { any }?, duration: number?)
    configTable = configTable or {}
    StarterGui:SetCore("SendNotification", {
        Title = title,
        Text = text,
        Callback = notifyBindable,
        Button1 = configTable.Button1,
        Button2 = configTable.Button2,
        Duration = duration
    })
    if configTable.Callback then
        notifyBindable.OnInvoke = configTable.Callback
    end
end

local function setgenv(key: string, value: any)
    pcall(function()
        getgenv()[key] = value
    end)
end

if getgenv and getgenv().QUIZBOT_RUNNING then
    if Telemetry then Telemetry:Log("script.error", {reason = "already_running"}, "blocked") end
    notify("quizbot is already running", "You cannot run two instances of quizbot at once")
    return
end
setgenv("QUIZBOT_RUNNING", true)
if Telemetry then Telemetry:Log("script.execution", {status = "started"}, "started") end

local function copyLatestScript() -- copies latest loadstring version of the script to clipboard
    if not setclipboard then
        notify("Clipboard unavailable", "Your executor does not support copying to the clipboard")
        return
    end
    setclipboard('loadstring(game:HttpGet("https://raw.githubusercontent.com/DigitalizedDream/Kofi-QuizBot/master/quizbot.luau", true))()')
    notify("Script copied", "The latest version of quizbot has been copied to your clipboard")
end

local DATA_FILENAME = "quizbot_data.json"
type dataValueType = string | number | boolean
local data: {[string]: dataValueType} = {}
if isfile and readfile then
    local fileExists, exists = pcall(isfile, DATA_FILENAME)
    if fileExists and exists then
        local readSuccess, savedData = pcall(function()
            return HttpService:JSONDecode(readfile(DATA_FILENAME))
        end)
        if readSuccess and type(savedData) == "table" then
            data = savedData
        else
            warn("quizbot data warning | Saved settings file is invalid; defaults will be used")
        end
    end
end

local function writeToDataFile(key: string, value: dataValueType)
    if not writefile then
        notify("Can't write to file", "Your exploit does not support the writefile function. Your settings will not be saved.")
        return
    end
    local previousValue = data[key]
    data[key] = value
    if Telemetry then Telemetry:Action("settings.changed", {setting = key, value = tostring(value)}) end
    local writeSuccess, writeError = pcall(function()
        writefile(DATA_FILENAME, HttpService:JSONEncode(data))
    end)
    if not writeSuccess then
        data[key] = previousValue
        warn("quizbot data error | " .. tostring(writeError))
        notify("Can't save settings", "The settings file could not be written")
    end
end
local function getDataFileValue(key: string): dataValueType?
    return data[key]
end

local API_BASE_URL = "https://shkpktwqfcrsbwltszqn.supabase.co/functions/v1/kofi-api/v1"
local QUIZ_CACHE_FILENAME = "quizbot_quiz_cache.json"

local function getApiJson(url: string)
    local success, result = pcall(function()
        local response = game:HttpGet(url, true)
        return HttpService:JSONDecode(response)
    end)
    if not success or type(result) ~= "table" then
        return nil
    end
    return result
end

local function postApiJson(path: string, payload)
    local success, response = pcall(function()
        return game:HttpPost(API_BASE_URL..path, HttpService:JSONEncode(payload))
    end)
    if not success then warn("[Kofi QuizBot] API request failed: "..tostring(response)); return nil end
    local decoded, result = pcall(function() return HttpService:JSONDecode(response) end)
    if not decoded or type(result) ~= "table" then warn("[Kofi QuizBot] API returned an invalid response."); return nil end
    return result
end

local function refreshGameConfig()
    local result = getApiJson(API_BASE_URL.."/game/config")
    if not result then warn("[Kofi QuizBot] Could not refresh administrator configuration."); return false end
    gameConfig = result
    table.clear(gameBlacklist)
    for _, userId in ipairs(result.blacklisted_user_ids or {}) do gameBlacklist[tonumber(userId)] = true end
    return true
end

local function submitApiAttempt(attempt)
    local success, response = pcall(function()
        local body = HttpService:JSONEncode(attempt)
        return game:HttpPost(API_BASE_URL.."/attempts", body)
    end)
    if not success then
        if Telemetry then Telemetry:Log("script.error", {action = "quiz_attempt_upload", reason = tostring(response)}, "failed") end
        warn("quizbot stats error | Attempt upload failed: "..tostring(response))
        return false
    end

    local decodedSuccess, result = pcall(function()
        return HttpService:JSONDecode(response)
    end)
    if not decodedSuccess or type(result) ~= "table" or result.success ~= true then
        if Telemetry then Telemetry:Log("script.error", {action = "quiz_attempt_upload", reason = "api_rejected"}, "failed") end
        warn("quizbot stats error | API rejected attempt: "..tostring(response))
        return false
    end
    return true
end

local function recordApiAnswer(player: Player, questionObject, answerIndex: number)
    local answerId = questionObject.answerIds and questionObject.answerIds[answerIndex]
    if not answerId or not questionObject.apiQuizId or not questionObject.apiQuestionId then
        return
    end

    local userId = player.UserId
    local record = quizAttemptRecords[userId]
    if not record then
        record = {
            roblox_user_id = userId,
            display_name = player.Name,
            quiz_id = questionObject.apiQuizId,
            quiz_version = questionObject.apiQuizVersion,
            answers = {},
            answer_indexes = {},
        }
        quizAttemptRecords[userId] = record
    end

    if record.quiz_id ~= questionObject.apiQuizId or record.quiz_version ~= questionObject.apiQuizVersion then
        return
    end

    local responseTime = math.max(0, math.floor(((tick() - (questionObject.startedAt or tick())) * 1000) + 0.5))
    local answerEntry = {
        question_id = questionObject.apiQuestionId,
        answer_id = answerId,
        response_time_ms = math.min(responseTime, 300000),
    }
    if Telemetry then
        Telemetry:Action("quiz.player_answer", {
            player_user_id = tostring(player.UserId),
            player_username = player.Name,
            quiz_id = tostring(questionObject.apiQuizId),
            question_id = tostring(questionObject.apiQuestionId),
            answer_index = answerIndex,
            response_time_ms = answerEntry.response_time_ms
        })
    end
    local existingIndex = record.answer_indexes[questionObject.apiQuestionId]
    if existingIndex then
        record.answers[existingIndex] = answerEntry
    else
        table.insert(record.answers, answerEntry)
        record.answer_indexes[questionObject.apiQuestionId] = #record.answers
    end
end

local function publishQuizAttempts()
    local submittedCount = 0
    local failedCount = 0

    for _, record in pairs(quizAttemptRecords) do
        record.answer_indexes = nil
        if #record.answers > 0 then
            if submitApiAttempt(record) then
                submittedCount += 1
            else
                failedCount += 1
            end
        end
    end

    table.clear(quizAttemptRecords)
    if Telemetry then
        Telemetry:Action("quiz.results_published", {
            submitted_players = submittedCount,
            failed_players = failedCount,
            total_players = submittedCount + failedCount
        })
    end
    if submittedCount > 0 then
        print("[Kofi QuizBot] Published "..submittedCount.." player quiz attempt(s) to global stats.")
    end
    if failedCount > 0 then
        notify("Some stats could not be published", failedCount.." player attempt(s) failed to upload. Check the executor console.")
    end
end

local function checkApiAnswer(questionObject, answerIndex: number): boolean?
    local answerId = questionObject.answerIds and questionObject.answerIds[answerIndex]
    if not answerId then
        return nil
    end
    local url = API_BASE_URL.."/check-answer?quiz_id="..questionObject.apiQuizId
        .."&question_id="..questionObject.apiQuestionId
        .."&answer_id="..answerId
        .."&version="..tostring(questionObject.apiQuizVersion)
    local result = getApiJson(url)
    if not result or type(result.correct) ~= "boolean" then
        return nil
    end
    return result.correct
end

local function resolveCorrectAnswerIndex(questionObject): number?
    if not questionObject.apiQuizId or not questionObject.answerIds then
        return questionObject.rightAnswerIndex
    end
    for index = 1, #questionObject.answerIds do
        local result = checkApiAnswer(questionObject, index)
        if result == true then
            questionObject.rightAnswerIndex = index
            questionObject.rightAnswer = letters[index]
            return index
        elseif result == nil then
            warn("quizbot API warning | Could not verify the correct answer")
            return nil
        end
    end
    return nil
end

-- Check GitHub and automatically replace this startup copy when a newer version exists.
-- This runs before quizbot creates its gameplay tasks/connections, so the old copy can
-- safely hand off to the freshly downloaded script without leaving active gameplay loops.
local LATEST_VERSION_URL = "https://raw.githubusercontent.com/DigitalizedDream/Kofi-QuizBot/master/version_number.luau"
local LATEST_SCRIPT_URL = "https://raw.githubusercontent.com/DigitalizedDream/Kofi-QuizBot/master/quizbot.luau"

local versionCheckSuccess, LATEST_VERSION = pcall(function()
    local versionSource = game:HttpGet(LATEST_VERSION_URL, true)
    local versionChunk = loadstring(versionSource)
    assert(type(versionChunk) == "function", "GitHub version file could not be compiled")
    return versionChunk()
end)

local function isNewerVersion(remoteVersion: string, localVersion: string): boolean
    local remoteParts = string.split(remoteVersion, ".")
    local localParts = string.split(localVersion, ".")
    local partCount = math.max(#remoteParts, #localParts)

    for index = 1, partCount do
        local remotePart = tonumber(remoteParts[index]) or 0
        local localPart = tonumber(localParts[index]) or 0
        if remotePart > localPart then
            return true
        elseif remotePart < localPart then
            return false
        end
    end

    return false
end

local outdated = versionCheckSuccess
    and type(LATEST_VERSION) == "string"
    and LATEST_VERSION ~= ""
    and isNewerVersion(LATEST_VERSION, VERSION)

if outdated then
    if Telemetry then Telemetry:Action("script.auto_update", {from = VERSION, to = LATEST_VERSION}) end
    notify("QuizBot update found", "Updating "..VERSION.." → "..LATEST_VERSION.."...", nil, 8)

    local updateSuccess, updateError = pcall(function()
        local latestSource = game:HttpGet(LATEST_SCRIPT_URL, true)
        assert(type(latestSource) == "string" and #latestSource > 0, "GitHub returned an empty script")
        local latestChunk = loadstring(latestSource)
        assert(type(latestChunk) == "function", "The latest script could not be compiled")

        -- Release the single-instance lock immediately before starting the replacement.
        -- The new copy will acquire it during its own startup.
        setgenv("QUIZBOT_RUNNING", false)
        latestChunk()
    end)

    if updateSuccess then
        return
    end

    -- If download/compilation/execution fails, leave this copy usable.
    setgenv("QUIZBOT_RUNNING", true)
    warn("quizbot update error | "..tostring(updateError))
    notify("Automatic update failed", "Continuing with version "..VERSION..". Check your executor's HTTP/loadstring support.", nil, 10)
end

print("[Kofi QuizBot] Running version "..VERSION)
if Telemetry then Telemetry:Action("script_ready", {version = VERSION}) end

local function EscapePattern(pattern: string) -- escapes magic characters in pattern
    local escapePattern = "[%(%)%.%%%+%-%*%?%[%]%^%$]"
    return string.gsub(pattern, escapePattern, "%%%1")
end

local antiFilteringDone: boolean
local importantMessageSent: boolean -- if a important message that needs to be resent if filtered has been sent recently
local messageBeforeFilter: string
local answeredByAltMessage: string -- alt message specially for the correct answer text
local mainQuestionSent: boolean
local messageFiltered: boolean -- set to false once main question gets asked successfully without being filtered
local lastMessageTime: number -- time at which the last message was picked up by the antifilering function
function SendMessageWhenReady(message: string, important: boolean?, altMessage: string?) -- sends message so roblox won't rate limit it. if message is "important", script will send it again if it gets filtered/tagged first time. Altmessage is the message to send instead of original if it gets tagged
    if not quizRunning or settings.disableChat then
        return
    end
    if not settings.repeatTagged then
        important = false
    end
    if important then
        importantMessageSent = true
        messageBeforeFilter = message
        answeredByAltMessage = altMessage
        messageFiltered = false
        antiFilteringDone = false
    end
    if tick() - timeSinceLastMessage >= minMessageCooldown then
        Chat(message)
        timeSinceLastMessage = tick()
    else
        task.wait(minMessageCooldown - (tick() - timeSinceLastMessage))
        if not quizRunning then
            return
        end
        Chat(message)
        timeSinceLastMessage = tick()
    end
    if important then
        lastMessageTime = tick()
        while (not antiFilteringDone or mainQuestionSent) and quizRunning and settings.repeatTagged do -- yields until the anti filter functions have done their job
            task.wait()
            if tick() - lastMessageTime > 4.5 then -- prevents the antifiltering functions yielding forever in case the message fails to send
                notify("Failed to Send Quiz Message", "Message rate limit exceeded. Avoid sending messages in the chat while a quiz is running. This could also be caused by high network latency.", nil, 10)
                messageFiltered = true -- the message not sending at all is equivalent to it being filtered
                break
            end
        end
    end
    importantMessageSent = false
end

-- Booth Game integration may break at any point. I won't bother fixing it every time they update the remote events
local boothGame = (placeId == 8351248417)
local signRemote
local changeSignTextRemote
local boothFunction
if placeId == 8351248417 then
    -- For updating sign text
    signRemote = replicatedStorage:WaitForChild("Remotes").SettingsRem
    changeSignTextRemote = replicatedStorage.SharedModules.TextInputPrompt.TextInputEvent
    -- For changing the booth text and getting current booth text/image
    boothFunction = replicatedStorage.Remotes.Booth.BoothFunc
end

local function UpdateSignText(text: string)
    local sign = localPlayer.Character:FindFirstChild("Text Sign") or localPlayer.Backpack:FindFirstChild("Text Sign")
    if not sign then
        return
    end
    signRemote:FireServer("SignServer")
    changeSignTextRemote:FireServer({text})
end

local currentText = ""
-- After quiz is done, reset booth text to what it was previously
local originalBoothText = ""
local boothDecalId = 0
local function CaptureBoothTextAndImage()
    if not boothGame or not boothFunction then
        return
    end
    local result = boothFunction:InvokeServer("GetMyBoothTextImage")
    -- Don't update originalBoothText if the text has been set by UpdateBoothgameTexts()
    if result then
        if result.Text and result.Text ~= currentText then
            originalBoothText = result.Text
        end
        if result.IID then
            boothDecalId = result.IID
        end
    end
end

local function UpdateBoothText(text: string)
    task.spawn(boothFunction.InvokeServer, boothFunction, "ChangeTIM", text, boothDecalId)
end

-- Since the question timeout starts immediately after the
-- last answer option has been said, its reading time becomes "owed".
-- quizbot must ensure that the last answer option remains visible for this time.
-- Currently, this is only used by booth game intergariton, and the value of
-- this variable is the tick at which the debt will have been repaid
local readTimeOwedTick = 0

-- Updates both the sign and booth text (if enabled)
local lastUpdateTick = 0
local MIN_BOOTHGAME_UPDATE_COOLDOWN = 1
local function UpdateBoothgameTexts(text: string, imporant: boolean)
    if boothGame and text then
        if not imporant and settings.boothGameFullMode and readTimeOwedTick > tick() then
            return
        end
        -- Enforce minimum rate limit
        local timeSinceLastUpdate = tick() - lastUpdateTick
        if timeSinceLastUpdate < MIN_BOOTHGAME_UPDATE_COOLDOWN then
            -- If important, wait until an update can be performed instead of skipping
            if imporant then
                task.wait(MIN_BOOTHGAME_UPDATE_COOLDOWN - timeSinceLastUpdate)
            else
                return
            end
        end

        if settings.signStatus and signRemote and changeSignTextRemote then
            UpdateSignText(text)
        end
        if settings.boothStatus and boothFunction then
            if text == "" then
                UpdateBoothText(originalBoothText)
            else
                UpdateBoothText(text)
            end
        end
        currentText = text
        lastUpdateTick = tick()
    end
end

-- Disables the annoying notificaion boxes from popping up each time sign/booth is updated
local function SuppressBoothGameNotifications(suppress: boolean)
    if not boothGame or not settings.boothGameSuppressNotifs then
        return
    end
    local pushNotifScreenGui = localPlayer.PlayerGui:FindFirstChild("PushNotif")
    local pushNotifSound = replicatedStorage.SharedModules.PushHandler.Presets.MainPreset.Sound
    if pushNotifScreenGui then
        pushNotifScreenGui.Enabled = not suppress
    end
    if pushNotifSound then
        pushNotifSound.Volume = if suppress then 0 else 0.4 -- 0.4 is the default value
    end
end

local maxCharactersInMessage = 200
if placeId == 5118029260 then -- GRP cuts down messages at 100 characters
    maxCharactersInMessage = 100
end

local endMessage = "🏁 Quiz ended"

local function CalculateReadTime(text: string): number
    local timeToWait = #string.split(text, " ") * 0.4
    if timeToWait < minMessageCooldown then
        timeToWait = minMessageCooldown
    end
    return timeToWait
end
-------

--- Question OOP ---
local question = {}
question.__index = question

function question.New(quesitonText: string, options: { string }, value: number)
    local newQuestion = {}
    newQuestion.mainQuestion = quesitonText
    newQuestion.answers = options
    newQuestion.rightAnswer = letters[1]
    newQuestion.rightAnswerIndex = 1
    value = value or 1
    newQuestion.value = value
    setmetatable(newQuestion, question)
    return newQuestion
end

function question:Ask(): boolean
    if not quizRunning then
        return false
    end
    answerOptionsSaid = 0
    if self.answerIds then
        local answerPairs = {}
        for index, answerText in ipairs(self.answers) do
            answerPairs[index] = { text = answerText, id = self.answerIds[index] }
        end
        answerPairs = shuffle(answerPairs)
        for index, answerPair in ipairs(answerPairs) do
            self.answers[index] = answerPair.text
            self.answerIds[index] = answerPair.id
        end
        self.rightAnswerIndex = nil
        self.rightAnswer = nil
    else
        local rightAnswerBeforeShuffle = self.answers[self.rightAnswerIndex]
        self.answers = shuffle(self.answers)
        self.rightAnswerIndex = table.find(self.answers, rightAnswerBeforeShuffle)
        self.rightAnswer = letters[self.rightAnswerIndex]
    end
    if self.value > 1 then
        if settings.boothGameFullMode then
            UpdateBoothgameTexts("⭐ "..self.value.."x points", true)
        end
        SendMessageWhenReady("⭐ | "..self.value.."x points for question")
        task.wait(2)
    end
    questionAnsweredBy = nil
    UpdateBoothgameTexts(self.mainQuestion, true)
    currentQuestion = self
    self.startedAt = tick()
    questionPoints = self.value
    mainQuestionSent = true
    SendMessageWhenReady("🎙️ | "..self.mainQuestion, true)
    if messageFiltered then
        task.wait(3)
        Chat("➡️ | Repeated filtering detected. Skipping to the next question...")
        return false
    end
    local waitTime = CalculateReadTime(self.mainQuestion)
    local timeWaited = 0
    while waitTime > timeWaited do -- check if someone answered every 0.1ms while waiting to send options
        if questionAnsweredBy or not quizRunning then
            return true
        end
        task.wait(0.1)
        timeWaited += 0.1
    end
    for i, v in ipairs(self.answers) do
        if questionAnsweredBy or not quizRunning then
            return true
        end
        if i ~= 1 then
            task.wait(CalculateReadTime(self.answers[i - 1]))
        end
        if questionAnsweredBy or not quizRunning then
            return true
        end
        local answerOptionText = letters[i]..")"..v -- 1 = A) 2 = B) 3 = C) etc.
        if settings.boothGameFullMode then
            UpdateBoothgameTexts(answerOptionText, true)
        end
        SendMessageWhenReady(answerOptionText, true)
        answerOptionsSaid = i
        readTimeOwedTick = tick() + CalculateReadTime(self.answers[i])
    end
end

local function splitIntoMessages(itemTable: { string }, separtor: string, clearFilter: boolean?, waitTime: number?) -- split table into multiple messages to prevent roblox cutting down the message
    local tempItemList = {}
    local messages = {}
    local currentLength = 0
    for _, item in itemTable do
        if currentLength + #item + (#separtor * #tempItemList) + 6 >= maxCharactersInMessage then -- maxCharactersInMessage characters is the limit for chat messages in Roblox. For each item, we are adding a sepatator. +6 at end for " [x/x]" at the end of message
            local conctatTable = table.concat(tempItemList, separtor)
            table.insert(messages, conctatTable)
            table.clear(tempItemList)
            table.insert(tempItemList, item)
            currentLength = #item
        else
            table.insert(tempItemList, item)
            currentLength = currentLength + #item
        end
    end
    table.insert(messages, table.concat(tempItemList, separtor))
    for messageIndex, message in messages do
        if quizRunning then
            return
        end
        local messageNumberString = string.format("(%d/%d)", messageIndex, #messages) -- [current message/amount of messages]
        if messageIndex == 2 or messageIndex == 3 then
            if clearFilter then
                Chat("Waiting for filter...", true) -- hacky solution that prevents the second message getting filtered (works sometimes)
            end
            task.wait(5)
        end
        if quizRunning then
            return
        end
        Chat(message.." "..messageNumberString, true)
        task.wait(waitTime or CalculateReadTime(message) * 0.7) -- multiplied by 0.7 because full read time is too long for longer texts
    end
end

local antiAfkEnabled = false
local function EnableAntiAfk() -- prevents Roblox kicking the player after 20 minutes of inactivity
    -- credit to IY for antiafk code: https://github.com/EdgeIY/infiniteyield/tree/master
    if antiAfkEnabled then
        return
    end
    local GC = getconnections or get_signal_cons
	if GC then
		for i, v in pairs(GC(localPlayer.Idled)) do
			if v["Disable"] then
				v["Disable"](v)
			elseif v["Disconnect"] then
				v["Disconnect"](v)
			end
		end
	else
		local VirtualUser = cloneref(game:GetService("VirtualUser"))
		localPlayer.Idled:Connect(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new())
		end)
	end
    antiAfkEnabled = true
    notify("Anti-AFK enabled successfully", "You will not get kicked for being idle")
end

--- Category OOP ---
local categoryManager = {}
local categories = {}
categories.categoryList = {}
categories.numberOfDifficulties = {}
categoryManager.__index = categoryManager

--[[Category table reference:
categories = {
    categoryList = {
        [categoryName] = {
            easy = {{quiz1Questions}, {quiz2Questions}},
            medium = {...},
            ...
        },
        [categoryName2] = {
            easy = {{quiz1Questions}, {quiz2Questions}},
            medium = {...},
            ...
        }
    }
    numberOfDifficulties = {
        [categoryName] = 2
        [categoryName2] = 3
        ...
    }
}
]]--

local difficultyOrder = {"", "easy", "medium", "hard"} -- the order in which difficulties should appear when sending the category list
function categoryManager.New(categoryName: string, difficulty: string?)
    difficulty = difficulty or "" -- if difficulty is not specified, use blank
    difficulty = string.lower(difficulty)
    if not categories.categoryList[categoryName] then
		categories.categoryList[categoryName] = {}
        categories.numberOfDifficulties[categoryName] = 0
	end
    if not categories.categoryList[categoryName][difficulty] then
		categories.categoryList[categoryName][difficulty] = {}
        categories.numberOfDifficulties[categoryName] += 1
        if not table.find(difficultyOrder, difficulty) then
            table.insert(difficultyOrder, difficulty)
        end
	end
    table.insert(categories.categoryList[categoryName][difficulty], {})
    local newCategory = categories.categoryList[categoryName][difficulty][#categories.categoryList[categoryName][difficulty]] -- get the new category at the end of it's difficulty table
    setmetatable(newCategory, categoryManager)
    return newCategory
end

function categoryManager:Add(quesitonText: string, options: { string }, value: number?, customQuestion: table?)
    self = customQuestion or self
    local newQuestion = question.New(quesitonText, options, value)
    table.insert(self, newQuestion)
end

local function getDisplayNameByUsername(username)
    local displayName = players:FindFirstChild(username) and players:FindFirstChild(username).DisplayName
    return displayName
end

--- Points OOP ---
local pointManager = {}
local userPoints = {}
local UpdateUILeaderboard, ClearLeaderboardLabels -- Defined later

function pointManager.NewAccount(player)
    userPoints[player.Name] = {}
    local playerPoints = userPoints[player.Name] -- Tables are passed by reference so this will update the original table
    -- Save displayname when creating an account to preserve it when the user leaves the game
    -- This is needed when settings.removeLeavingPlayersFromLB is false
    playerPoints.DisplayName = getDisplayNameByUsername(player.Name)
    playerPoints.GlobalPoints = 0
    playerPoints.CurrentQuizPoints = 0
    return playerPoints
end

function pointManager.AddPoints(player, points: number, type: string)
    points = tonumber(points) or 1
    if not type then
        type = "All"
    end
    local playerAccount = userPoints[player.Name]
    if not playerAccount then
        playerAccount = pointManager.NewAccount(player)
    end
    if type == "All" then
        playerAccount.GlobalPoints += points
        if quizRunning then
            playerAccount.CurrentQuizPoints += points
        end
    elseif playerAccount[type] then
        playerAccount[type] += points
    end
    UpdateUILeaderboard(type)
end

function pointManager.ClearQuizPoints()
    for _, v in pairs(userPoints) do
        v.CurrentQuizPoints = 0
    end
    ClearLeaderboardLabels("CurrentQuizPoints")
end

function pointManager.RemoveAccount(player)
    if userPoints[player.Name] then
        userPoints[player.Name] = nil
        UpdateUILeaderboard("All")
    end
end

function pointManager.ResetAllPoints()
    for _, v in pairs(userPoints) do
        v.GlobalPoints = 0
        v.CurrentQuizPoints = 0
    end
    ClearLeaderboardLabels("CurrentQuizPoints")
    ClearLeaderboardLabels("GlobalPoints")
end
-------

-- Used for low priority messages, will not wait
local function SendMessageIfPossible(message)
    timeSinceLastMessage = tick() - timeSinceLastMessage
    if timeSinceLastMessage > 2.5 then
        Chat(message)
        timeSinceLastMessage = tick()
    end
end

local function startChatListening(message: string, player: Player)
    if gameBlacklist[player.UserId] or quizPaused then return end
    local messageContent = string.upper(message) or ""
    if not currentQuestion or questionAnsweredBy or table.find(userCooldowns, player.Name) or table.find(blockedPlayers, player.Name) or table.find(submittedAnswer, player.Name) or (whiteListEnabled and not table.find(whiteListedplayers, player.Name)) then
        return
    end
    local matchAnswer
    local minLenght = 4
    if currentQuestion.rightAnswerIndex then
        local correctAnswer = currentQuestion.answers[currentQuestion.rightAnswerIndex]
        if correctAnswer and #correctAnswer < minLenght then
            minLenght = #correctAnswer
        end
    else
        for _, answerText in ipairs(currentQuestion.answers) do
            if #answerText < minLenght then
                minLenght = #answerText
            end
        end
    end
    local escapedMessage = EscapePattern(messageContent)
    if #messageContent >= minLenght then
        for _, v in ipairs(currentQuestion.answers) do
        local escapedAnswer = EscapePattern(v)
            if v:upper() == messageContent then
                matchAnswer = v
                break
            elseif (string.match(v:upper(), escapedMessage) and #string.match(v:upper(), escapedMessage) >= minLenght) or string.match(messageContent, escapedAnswer:upper()) then
                if matchAnswer then -- no more than 1 match
                    return
                end
                matchAnswer = v
            end
        end
    end
    local matchingLetter = nil
    if not matchAnswer then -- check if single letter is specified. For example: "I think it is B"
        local senderCharacter = player.Character
        local character = localPlayer.Character
        if not senderCharacter or not character then
            return
        end

        local patterns = {}
        patterns[1] = "%s([A-"..letters[#currentQuestion.answers].."])%s" -- checks for letter surrounded by spaces on both sides (ex: "I think B is the right answer")
        patterns[2] = "%s([B-"..letters[#currentQuestion.answers].."])$" -- checks for letter with space before it at the end of the string (ex: "I think it is B"). A excluded to prevent false matches (ex: "It is *a* dog")
        patterns[3] = "^([A-"..letters[#currentQuestion.answers].."])%s" -- checks for letter with space after it at the beginning of the string (ex: "B I think")
        patterns[4] = "^([A-"..letters[#currentQuestion.answers].."])$" -- checks for letter with no spaces after or before it (ex: "B")

        messageContent = string.gsub(messageContent, "[%).?!]", "") -- removes ), ., ?, and ! to recognize people saying a), b., c?, or d!
        local magnitude = (character:GetPivot().Position - senderCharacter:GetPivot().Position).Magnitude -- make sure sender is not too far away to prevent false matches
        if magnitude < 10 then
            for i = 1, 4 do
                local match = messageContent:match(patterns[i])
                if match and table.find(letters, match) <= answerOptionsSaid then
                    if matchingLetter then -- if more than one match, return
                        return
                    end
                    matchingLetter = match
                end
            end
        else
            matchingLetter = messageContent:match(patterns[4])
            if matchingLetter then
                if table.find(letters, matchingLetter) > answerOptionsSaid then
                    matchingLetter = nil
                end
            end
        end
    end
    if matchingLetter or matchAnswer then
        local isCorrect = false
        local selectedAnswerIndex
        if currentQuestion.apiQuizId then
            selectedAnswerIndex = matchingLetter and table.find(letters, matchingLetter)
                or table.find(currentQuestion.answers, matchAnswer)
            if not selectedAnswerIndex then
                return
            end
            local checkedAnswer = checkApiAnswer(currentQuestion, selectedAnswerIndex)
            if checkedAnswer == nil then
                warn("quizbot API warning | Answer verification failed. The player can try again.")
                return
            end
            isCorrect = checkedAnswer
            if isCorrect then
                currentQuestion.rightAnswerIndex = selectedAnswerIndex
                currentQuestion.rightAnswer = letters[selectedAnswerIndex]
            end
        else
            isCorrect = matchingLetter == currentQuestion.rightAnswer
                or matchAnswer == currentQuestion.answers[currentQuestion.rightAnswerIndex]
        end

        if currentQuestion.apiQuizId then
            -- Keep the player's latest choice for this question. In Quiz mode, a
            -- player may retry after a wrong answer; the final choice is what gets
            -- included in their attempt. Kahoot already locks the first choice.
            recordApiAnswer(player, currentQuestion, selectedAnswerIndex)
        end

        if isCorrect then
            if mode == "Quiz" then
                questionAnsweredBy = player
                currentQuestion = nil
            else
                table.insert(submittedAnswer, player.Name)
                table.insert(answeredCorrectly, player.DisplayName)
                if #answeredCorrectly == 1 then
                    pointManager.AddPoints(player, questionPoints * 1.5) -- person who answers first gets 1.5x points
                else
                    pointManager.AddPoints(player, questionPoints)
                end
            end
        elseif mode == "Quiz" then
            if awaitingAnswer then
                SendMessageIfPossible("❌ | "..player.DisplayName.." wrong answer. Try again in "..tostring(settings.userCooldown).." seconds.")
            end
            local cooldownToken = (userCooldownTokens[player.Name] or 0) + 1
            userCooldownTokens[player.Name] = cooldownToken
            if not table.find(userCooldowns, player.Name) then
                table.insert(userCooldowns, player.Name)
            end
            task.delay(settings.userCooldown, function()
                if userCooldownTokens[player.Name] ~= cooldownToken then
                    return -- a newer cooldown has replaced this one
                end
                local cooldownIndex = table.find(userCooldowns, player.Name)
                if cooldownIndex then
                    table.remove(userCooldowns, cooldownIndex)
                end
                userCooldownTokens[player.Name] = nil
            end)
        elseif mode == "Kahoot" then
            table.insert(submittedAnswer, player.Name)
        end
    end
end

local filtersInARow = 0
local function processMessage(player: Player, message: string)
    if player ~= localPlayer and handleChatCommand and handleChatCommand(player, message) then return end
    if player ~= localPlayer then
        startChatListening(message, player)
    else
        if not (importantMessageSent or mainQuestionSent) or not quizRunning or not messageBeforeFilter or not settings.repeatTagged then
            return
        end
        message = string.gsub(message, "&amp;", "&") -- & gets picked up as &amp; Needs to be corrected back to &
        if messageBeforeFilter == message or (answeredByAltMessage and string.find(message, answeredByAltMessage)) then -- if message before and after filtering are exactly the same, the message has not been filtered
            filtersInARow = 0
            messageFiltered = false
            mainQuestionSent = false
            antiFilteringDone = true
            return
        elseif math.abs(#message - #messageBeforeFilter) > 8 or not string.find(message, "#") then -- if the lenght is diffrent from messageBeforeFilter the message is unrelated. Also give some space for diffrence to account for roblox weirdness with filtered lengh being diffrent from original lenght. Also checks for # to see if at least part of the message got tagged
            return
        elseif mainQuestionSent and messageFiltered then -- if the main question got sent once and got filtered, don't try again
            mainQuestionSent = false
            antiFilteringDone = true
            return
        end
        lastMessageTime = tick() + 5 -- add 5 to account for the antifiltering wait procedures
        messageFiltered = true
        filtersInARow += 1
        if filtersInARow == 1 then
            SendMessageWhenReady("🔁 | Waiting for filter to clear and resending filtered message...")
            task.wait(5) -- waiting makes the the filtering system less agressive
        elseif filtersInARow == 2 then
            SendMessageWhenReady("🔁 | Resending previous message because of chat filter...")
            task.wait(6)
        else
            SendMessageWhenReady("Attempting to get around Roblox tagging. Please wait...")
            task.wait(6)
            filtersInARow = 0
        end
        if not quizRunning then
            return
        end
        if questionAnsweredBy and answeredByAltMessage then -- proceed to say message after question asnwered only if the message is the message with the correct answer
            SendMessageWhenReady(answeredByAltMessage)
            antiFilteringDone = true
            return
        elseif questionAnsweredBy then
            antiFilteringDone = true
            return
        end
        SendMessageWhenReady(messageBeforeFilter)
        antiFilteringDone = true
    end
end

local chatConnection = textChatService.MessageReceived:Connect(function(textChatMessage)
    local player = if textChatMessage.TextSource then players:GetPlayerByUserId(textChatMessage.TextSource.UserId) else nil
    if not player then
        return
    end
    local message = textChatMessage.Text
    processMessage(player, message)
end)

local function awaitAnswer(targetQuestion)
    skipCurrentQuestion = false
    if not quizRunning then
        return
    end
    awaitingAnswer = true
    local timeIsOut = false
    local function Timeout()
        if not quizRunning then
            return
        end
        local remaining = settings.questionTimeout
        while remaining > 0 and quizRunning and not skipCurrentQuestion do
            if quizPaused then task.wait(0.25) else remaining -= task.wait(1) end
        end
        if not quizRunning or skipCurrentQuestion then return end
        local correctIndex = targetQuestion.rightAnswerIndex
        if targetQuestion.apiQuizId and not correctIndex then
            correctIndex = resolveCorrectAnswerIndex(targetQuestion)
        end
        local correctAnswerText = if correctIndex then letters[correctIndex]..")"..targetQuestion.answers[correctIndex] else "Answer unavailable"
        UpdateBoothgameTexts("⏰ "..correctAnswerText, true)
        timeIsOut = true
        currentQuestion = nil
        questionAnsweredBy = nil
        awaitingAnswer = false
        SendMessageWhenReady("⏰ | Time is out! Correct answer was: "..correctAnswerText, true)
    end
    local function SignTime()
        timeLeft = settings.questionTimeout
        while timeLeft > 0 and not skipCurrentQuestion do
            if quizPaused then task.wait(0.25); continue end
            if questionAnsweredBy then
                return
            end
            local roundedTimeLeft = math.round(math.abs(timeLeft))
            -- Only update on even numbers to prevent rate limits
            if roundedTimeLeft % 2 == 0 then
                if settings.romanNumbers then
                    task.defer(UpdateBoothgameTexts, tostring(intToRoman(roundedTimeLeft))) -- convert to roman number and then convert to string
                else
                    task.defer(UpdateBoothgameTexts, tostring(roundedTimeLeft))
                end
            end
            timeLeft -= task.wait(1)
        end
    end
    local timeoutCoroutine = coroutine.create(Timeout)
    local signTimeCoroutine = coroutine.create(SignTime)
    coroutine.resume(timeoutCoroutine)
    if boothGame then
        coroutine.resume(signTimeCoroutine)
    end

    if mode == "Quiz" then
        -- Wait for the question to be answered or the timeoutCoroutine to end
        -- Simply checking the timeIsOut variable is not sufficient, as the SendMessageWhenReady function may still be running
        while questionAnsweredBy == nil and (table.find({"normal", "running", "suspended"}, coroutine.status(timeoutCoroutine))) and quizRunning and not skipCurrentQuestion do task.wait() end
        if skipCurrentQuestion then
            if coroutine.status(timeoutCoroutine) ~= "dead" then coroutine.close(timeoutCoroutine) end
            if coroutine.status(signTimeCoroutine) ~= "dead" then coroutine.close(signTimeCoroutine) end
            currentQuestion = nil; questionAnsweredBy = nil; awaitingAnswer = false; skipCurrentQuestion = false
            return
        end
        if timeIsOut or not quizRunning then
            return
        end
        coroutine.close(timeoutCoroutine)
        coroutine.close(signTimeCoroutine)
        pointManager.AddPoints(questionAnsweredBy, targetQuestion.value)
        task.delay(0.5, function() -- delayed to give time to the signtimecoroutine to stop changing sign text
            UpdateBoothgameTexts("✔️ "..targetQuestion.rightAnswer..")"..targetQuestion.answers[targetQuestion.rightAnswerIndex], true)
        end)
        SendMessageWhenReady("✔️ | "..questionAnsweredBy.DisplayName.." answered correctly. Answer was: "..targetQuestion.rightAnswer..")"..targetQuestion.answers[targetQuestion.rightAnswerIndex], true, "[Player name filtered] answered correctly. Answer was: "..targetQuestion.rightAnswer..")"..targetQuestion.answers[targetQuestion.rightAnswerIndex])
        questionAnsweredBy = nil
        awaitingAnswer = false
        table.clear(userCooldowns)
    else
        while table.find({"normal", "running", "suspended"}, coroutine.status(timeoutCoroutine)) and quizRunning and not skipCurrentQuestion do
            task.wait(1)
            if not quizPaused then questionPoints -= questionPoints / settings.questionTimeout end
        end
        if skipCurrentQuestion then
            if coroutine.status(timeoutCoroutine) ~= "dead" then coroutine.close(timeoutCoroutine) end
            if coroutine.status(signTimeCoroutine) ~= "dead" then coroutine.close(signTimeCoroutine) end
            table.clear(answeredCorrectly); table.clear(submittedAnswer); currentQuestion = nil; awaitingAnswer = false; questionPoints = 1; skipCurrentQuestion = false
            return
        end
        task.wait(2)
        if not quizRunning then
            return
        end
        if #answeredCorrectly > 0 then
            local tempuserList = {} -- split players into multiple messages to prevent roblox cutting down the message
            local currentLength = 37
            local firstIteration = true
            for _, user in pairs(answeredCorrectly) do
                if currentLength + #user + (2 * #tempuserList) >= maxCharactersInMessage then -- maxCharactersInMessage is the limit for chat messages in Roblox. For each user, we are adding 2 more characters (, )
                    if firstIteration then
                        SendMessageWhenReady("✔️ | Players who answered correctly: "..table.concat(tempuserList, ", "))
                        UpdateBoothgameTexts("✔️ "..targetQuestion.rightAnswer..")"..targetQuestion.answers[targetQuestion.rightAnswerIndex], true)
                        firstIteration = false
                    else
                        SendMessageWhenReady(table.concat(tempuserList, ", "))
                    end
                    task.wait(3)
                    table.clear(tempuserList)
                    table.insert(tempuserList, user)
                    currentLength = #user
                else
                    table.insert(tempuserList, user)
                    currentLength = currentLength + #user
                end
            end
            if #tempuserList > 0 then
                if firstIteration then
                    SendMessageWhenReady("✔️ | Players who answered correctly: "..table.concat(tempuserList, ", "))
                    firstIteration = false
                else
                    SendMessageWhenReady(table.concat(tempuserList, ", "))
                end
            end
        end
        table.clear(answeredCorrectly)
        table.clear(submittedAnswer)
        awaitingAnswer = false
        currentQuestion = nil
    end
end

--- Questions ---
-- Published quizzes are downloaded from Kofi API. A local cache keeps them available offline.
do
    local function readQuizCache()
        if not (isfile and readfile) then
            return nil
        end
        local success, cached = pcall(function()
            if not isfile(QUIZ_CACHE_FILENAME) then
                return nil
            end
            return HttpService:JSONDecode(readfile(QUIZ_CACHE_FILENAME))
        end)
        if success and type(cached) == "table" then
            return cached
        end
        return nil
    end

    local function writeQuizCache(quizData)
        if not writefile then
            return
        end
        local success, err = pcall(function()
            writefile(QUIZ_CACHE_FILENAME, HttpService:JSONEncode(quizData))
        end)
        if not success then
            warn("quizbot cache warning | Could not save downloaded quizzes: "..tostring(err))
        end
    end

    local function downloadPublishedQuizzes()
        -- One bulk request replaces the old catalog + 53 individual quiz requests.
        local response = getApiJson(API_BASE_URL.."/quizzes/bulk?limit=100")
        if not response or type(response.data) ~= "table" or #response.data == 0 then
            return nil
        end

        for _, quizDataEntry in ipairs(response.data) do
            if type(quizDataEntry.quiz) ~= "table" or type(quizDataEntry.quiz.id) ~= "string"
                or type(quizDataEntry.questions) ~= "table" then
                return nil
            end
        end
        return response.data
    end

    local quizData = downloadPublishedQuizzes()
    if quizData then
        task.spawn(writeQuizCache, quizData)
        print("[Kofi QuizBot] Updated published quizzes from the database.")
    else
        quizData = readQuizCache()
        if quizData then
            warn("quizbot API warning | Using the saved quiz cache because the database could not be reached.")
        else
            quizData = {}
            warn("quizbot API error | No published quizzes could be downloaded and no local cache exists.")
            notify("Quiz database unavailable", "Could not download quizzes and no saved quiz cache was found.")
        end
    end

    local loadedQuizCount = 0
    local loadedQuestionCount = 0
    for quizIndex, quizDataEntry in ipairs(quizData) do
        -- Yield periodically so large quiz banks do not monopolize the client frame.
        if quizIndex > 1 and (quizIndex - 1) % 5 == 0 then
            task.wait()
        end
        local quizInfo = quizDataEntry.quiz
        if type(quizInfo) == "table" and type(quizDataEntry.questions) == "table" then
            -- Match the website catalog: each published quiz is listed by its own title,
            -- rather than being grouped under its broader category and difficulty.
            local quizTitle = tostring(quizInfo.title or quizInfo.category or "Untitled Quiz")
            local category = categoryManager.New(quizTitle, "")
            local quizQuestionCount = 0

            for questionIndex, questionInfo in ipairs(quizDataEntry.questions) do
                if questionIndex > 1 and (questionIndex - 1) % 20 == 0 then
                    task.wait()
                end
                if type(questionInfo.question_text) == "string" and type(questionInfo.id) == "string"
                    and type(questionInfo.answers) == "table" and #questionInfo.answers >= 2 then
                    local answerTexts = {}
                    local answerIds = {}
                    for _, answerInfo in ipairs(questionInfo.answers) do
                        if type(answerInfo.answer_text) == "string" and type(answerInfo.id) == "string" then
                            table.insert(answerTexts, answerInfo.answer_text)
                            table.insert(answerIds, answerInfo.id)
                        end
                    end
                    if #answerTexts >= 2 and #answerTexts == #answerIds then
                        local newQuestion = question.New(questionInfo.question_text, answerTexts, questionInfo.points)
                        newQuestion.rightAnswer = nil
                        newQuestion.rightAnswerIndex = nil
                        newQuestion.answerIds = answerIds
                        newQuestion.apiQuizId = quizInfo.id
                        newQuestion.apiQuizVersion = quizInfo.published_version or quizInfo.version
                        newQuestion.apiQuestionId = questionInfo.id
                        newQuestion.explanation = questionInfo.explanation
                        table.insert(category, newQuestion)
                        quizQuestionCount += 1
                    end
                end
            end

            if quizQuestionCount > 0 then
                loadedQuizCount += 1
                loadedQuestionCount += quizQuestionCount
            end
        end
    end

    print("[Kofi QuizBot] Loaded "..loadedQuizCount.." database quizzes and "..loadedQuestionCount.." questions.")
end

-- Adds trailing zeros to a number to make it a certain length.
-- For example, addTrailingZeros(5, 3) returns "005"
local function addTrailingZeros(number: number, desiredLength: number): string
    local numberString = tostring(number)
    local lenghtDifference = desiredLength - string.len(numberString)
    return string.rep("0", math.max(0, lenghtDifference))..numberString
end

local categoryTable = {} -- Final list names of all quizzes, for example "Geography-easy", "Geography-medium", "Trivia-1", etc.
local categoryLookupTable = {} -- categoryLookupTable is used to get the actual quiz table from formatted category name

local function UpdateCategoryTable(categoryName: string, difficulties: table)
    local multipleDifficulties = categories.numberOfDifficulties[categoryName] > 1
    for difficulty, quizzes in difficulties do
        for index, quiz in quizzes do
            local listName
            -- if multiple quizzes exist in current difficulty, and there are more difficulties, add their difficulty and index at the end to distinguish them
            if #quizzes > 1 and multipleDifficulties then
                -- Add trailing zeros to prevent cases where a number such as "12" comes before "2"
                local finalIndex = addTrailingZeros(index, string.len(#quizzes))
                listName = categoryName.."-"..difficulty..finalIndex -- ex: flags-easy1, flags-easy2, flags-medium
                table.insert(categoryTable, listName)
            elseif multipleDifficulties and difficulty ~= "" then -- if multiple difficulties exist but only one quiz in current difficulty, only add the difficulty at the end
                listName = categoryName.."-"..difficulty -- ex: flags-hard
                table.insert(categoryTable, listName)
            -- if multiple quizzes exist under the same category, but all under the same difficulty, only add their index at the end
            elseif #quizzes > 1 or (difficulty == "" and multipleDifficulties) then
                local finalIndex = addTrailingZeros(index, string.len(#quizzes))
                listName = categoryName.."-"..finalIndex -- ex: history-1, history-2
                table.insert(categoryTable, listName)
            else
                listName = categoryName -- ex: flags
                table.insert(categoryTable, listName)
            end
            categoryLookupTable[listName] = {quiz, difficulty}
        end
    end
end

for categoryName, difficulties in categories.categoryList do
    UpdateCategoryTable(categoryName, difficulties)
end
table.sort(categoryTable, sortAlphabetically)

local function SortDifficulty(a, b)
	local aOrder = table.find(difficultyOrder, a:match("^(%a+)%d*$"))
	local bOrder = table.find(difficultyOrder, b:match("^(%a+)%d*$"))
    if not aOrder or not bOrder then
        return a < b
    elseif aOrder == bOrder then
		return a < b
	else
		return aOrder < bOrder
	end
end

local categoriesToSend: { string } = {} -- no suffixes, only category names. format should be: food and drink, flags, science
-- categoriesToSendDetailed sends if settings.sendDetailedCategorylist is true
local categoriesToSendDetailed: { string } = {} -- format should be: food and drink, flags [easy, easy2, medium, hard], science [easy, hard]

local function addToSendCategoryTable(categoryName: string, difficulties: { any })
    local formattedCategory = {}
    local iterator = 0
    local multipleDifficulties = categories.numberOfDifficulties[categoryName] > 1
    for difficulty, quizzes in difficulties do
        iterator += 1
        if #quizzes > 1 and multipleDifficulties then
            for index, quiz in quizzes do
                table.insert(formattedCategory, difficulty..index) -- "easy1, easy2"
            end
        elseif multipleDifficulties and difficulty == "" then
            table.insert(formattedCategory, difficulty.."1") -- to make sure that categories without a difficulty also get shown
        elseif multipleDifficulties then
            table.insert(formattedCategory, difficulty) -- "easy"
        elseif #quizzes > 1 then
            table.insert(formattedCategory, tostring(#quizzes)) -- "2, 4". simply indicates how many quizzes exist in that cateogry
        end
    end
    table.sort(formattedCategory, SortDifficulty) -- make sure easy always comes before medium, etc.
    if #formattedCategory > 0 then
        formattedCategory = categoryName.." ["..table.concat(formattedCategory, ", ").."]"
    else
        formattedCategory = categoryName
    end
    table.insert(categoriesToSendDetailed, formattedCategory)
    table.insert(categoriesToSend, categoryName)
end

for categoryName, difficulties in categories.categoryList do -- indexing categories for sending with sendCategories() function
    addToSendCategoryTable(categoryName, difficulties)
end
table.sort(categoriesToSend, sortAlphabetically)
table.sort(categoriesToSendDetailed, sortAlphabetically)

local firstTimeSendingCategories = true -- Roblox often filters the category table the first time you try to send it
local currentlySending: string? -- gives alert in this format: "[currentlySending] currently being sent"
local function sendCategories()
    if not quizRunning and not currentlySending then
        currentlySending = "Category list is"
        local waitTime = 5
        if firstTimeSendingCategories and settings.sendDetailedCategorylist then
            notify("Warning: possible filtering", "Turn off detailed categories in settings if the category list gets filtered")
            waitTime = 7
        end
        Chat("❓ | Quiz topics:", true)
        task.wait(3)
        -- only use the clear filter option when detailed leaderboards are on (more prone to filtering)
        if settings.sendDetailedCategorylist then
            splitIntoMessages(categoriesToSendDetailed, ", ", true, waitTime)
        else
            splitIntoMessages(categoriesToSend, ", ", false, waitTime)
        end
        if settings.sendDetailedCategorylist then
            firstTimeSendingCategories = false
        end
        currentlySending = nil
    elseif currentlySending then
        notify(`{currentlySending} currently being sent`, "Wait for it to finish sending before sending the category list")
    elseif quizRunning then
        notify("Can't send category list", "Can't send the category list while a quiz is running. Stop the quiz or wait for it to end")
    end
end

local  function IsCategoryEqual(categoryName: string, matchCategory: string, suffix: string): boolean -- true if the categories are the same with the modifies. (WWII-1, WWI) -> false (WWII-1, WWII) -> true
    if categoryName == matchCategory then
        return true
    end
    local pattern = "^"..EscapePattern(categoryName..suffix)
    return string.match(matchCategory, pattern) ~= nil
end

local function RemoveDuplicateCategories(targetTable: table, categoryName: string, suffix: string)
    local tempTable = table.clone(targetTable) -- to prevent weird stuff from happening when the loop removes items from the table while it is actively running
    for i = 1, #targetTable do
        if IsCategoryEqual(categoryName, targetTable[i], suffix) then -- remove all of the category's quizzes to prevent duplicates
            table.remove(tempTable, table.find(tempTable, targetTable[i]))
        end
    end
    return tempTable
end

local categoryDropdown
local function UpdateCategory(categoryName: string) -- reindexes the specified category
    categoriesToSend = RemoveDuplicateCategories(categoriesToSend, categoryName, "")
    categoriesToSendDetailed = RemoveDuplicateCategories(categoriesToSendDetailed, categoryName, " [")
    local difficulties = categories.categoryList[categoryName]
    addToSendCategoryTable(categoryName, difficulties)
    categoryTable = RemoveDuplicateCategories(categoryTable, categoryName, "-")
    UpdateCategoryTable(categoryName, difficulties)
end

local numberOfCategoriesPerDifficulty: { [string]: number } = {}
for categoryName, category in categoryLookupTable do -- find how many categories are in each difficulty group. Needed so autoplay knows when it's out of categories
    if not numberOfCategoriesPerDifficulty[category[2]] then
        numberOfCategoriesPerDifficulty[category[2]] = 1
    else
        numberOfCategoriesPerDifficulty[category[2]] += 1
    end
end
------------- Custom question OOP -------------
local CustomCategoryManager = {}
CustomCategoryManager.__index = CustomCategoryManager
local categoryNames = {}

local autoplayFilterDifficulties: { string } = {} -- array of difficulties that'll show up on the autoplay filter dropdown
local autoplayFilterDropdown
function CustomCategoryManager.New(categoryName: string, difficulty: string?)
    -- Do sorting and refresh category dropdown only when all custom categories are added
    CustomCategoryManager.scheduleRefresh()
    if type(categoryName) == "string" then
        if type(difficulty) ~= "string" then
            difficulty = "" -- if difficulty is not a string, use default (blank)
        else
            difficulty = string.lower(difficulty)
        end
        -- Register new difficulties once, then count every quiz added to that difficulty.
        if not numberOfCategoriesPerDifficulty[difficulty] or numberOfCategoriesPerDifficulty[difficulty] == 0 then
            numberOfCategoriesPerDifficulty[difficulty] = 0
            if difficulty == "" then
                table.insert(autoplayFilterDifficulties, "missing difficulty")
            else
                table.insert(autoplayFilterDifficulties, difficulty)
            end
            autoplayFilterDropdown:Refresh(autoplayFilterDifficulties)
        end
        numberOfCategoriesPerDifficulty[difficulty] += 1
        -- If a category with the same name already exists, use the existing name
        for name, _ in categories.categoryList do
            if string.lower(name) == string.lower(categoryName) then
                categoryName = name
            end
        end
        local newCategory = setmetatable(categoryManager.New(categoryName, difficulty), CustomCategoryManager)
        categoryNames[newCategory] = categoryName
        UpdateCategory(categoryNames[newCategory])
        return newCategory
    else
        print("Custom quiz error | CategoryName is not a string")
    end
    notify("Can't add custom quiz", "See the output for more information")
end

function CustomCategoryManager:Add(questionText: string, options: { string }, value: number?)
    if type(questionText) ~= "string" or questionText == "" then
        print("Custom quiz error | Question text must be a non-empty string")
        notify("Can't add custom question", "Question text must be a non-empty string")
        return
    end
    if type(options) ~= "table" or #options < 2 or #options > #letters then
        print("Custom quiz error | Options must contain between 2 and "..#letters.." answers")
        notify("Can't add custom question", "Add between 2 and "..#letters.." answer options")
        return
    end
    for index, option in ipairs(options) do
        if type(option) ~= "string" or option == "" then
            print("Custom quiz error | Answer option "..index.." must be a non-empty string")
            notify("Can't add custom question", "Every answer option must be a non-empty string")
            return
        end
    end
    if value ~= nil and (type(value) ~= "number" or value ~= value or value < 0 or value == math.huge) then
        print("Custom quiz error | Question value must be a finite, non-negative number")
        notify("Can't add custom question", "Question points must be a non-negative number")
        return
    end
    categoryManager:Add(questionText, options, value, self)
end

-- Schedules a sort & refresh of the category dropdown when custom category adding is done
function CustomCategoryManager.scheduleRefresh()
    if not CustomCategoryManager.refreshScheduled then
        CustomCategoryManager.refreshScheduled = true
        task.defer(function() -- Defer to run after all custom categories are added
            -- We're only running this once as it is expensive
            table.sort(categoriesToSend, sortAlphabetically)
            table.sort(categoriesToSendDetailed, sortAlphabetically)
            table.sort(categoryTable, sortAlphabetically)
            categoryDropdown:Refresh(categoryTable)
            CustomCategoryManager.refreshScheduled = false
        end)
    end
end

local function sortUserPoints(type)
    local array = {}
    for username, value in pairs(userPoints) do
        array[#array+1] = {username, value[type], value.DisplayName}
    end
    table.sort(array, function(a, b)
        return a[2] > b[2]
    end)
    return array
end

local medalEmojis = {"🥇 ", "🥈 ", "🥉 "}
local function sendLeaderboard(type: string, message: string, triggeredByUser: boolean?)
    if triggeredByUser and quizRunning then
        notify("Can't send LB", "Can't send LB while quiz is running. Stop the current quiz or wait for it to end")
        return
    elseif currentlySending then
        notify(`{currentlySending} currently being sent`, "Wait for it to finish sending before sending the leaderboard")
        return
    end
    currentlySending = "A LB is" -- abbreviate to LB to make sure text doesn't cut off in notification title
    local pointsArray
    message = message or ""
    if type == "Current quiz" then
        pointsArray = sortUserPoints("CurrentQuizPoints")
    else
        pointsArray = sortUserPoints("GlobalPoints")
    end
    task.wait(1.5)
    if triggeredByUser and quizRunning then
        return
    end
    for i = 1, 3 do
        if pointsArray[i] and pointsArray[i][2] > 0 then -- if entry exisits and player has more than 0 points
            if i == 1 then
                Chat(message..type.." leaderboard:")
            end
            local username = pointsArray[i][1]
            local displayName = pointsArray[i][3]
            local points = roundNumber(pointsArray[i][2], 1)
            local pointWord = if points > 1 then "points" else "point"
            task.wait(2.5)
            if triggeredByUser and quizRunning then
                return
            end
            Chat(medalEmojis[i]..displayName.." (@"..username..") - "..points.." "..pointWord)
            UpdateBoothgameTexts(medalEmojis[i]..displayName, true)
        end
    end
    task.wait(2.5)
    currentlySending = nil
end
local leaderboardLabels = {
    CurrentQuizPoints = {},
    GlobalPoints = {}
}
local function GetPointsAndUpdateLabels(type: string)
    local pointsArray = sortUserPoints(type)
    for index, label in leaderboardLabels[type] do
        if pointsArray[index] and pointsArray[index][2] > 0 then
            local username = pointsArray[index][1]
            local displayName = pointsArray[index][3]
            local points = roundNumber(pointsArray[index][2], 1)
            local pointWord = if points > 1 then "points" else "point"
            label:Set(`{medalEmojis[index]} {displayName} (@{username}) - {points} {pointWord}`)
        else
            label:Set(medalEmojis[index].." [Empty] - 0")
        end
    end
end
ClearLeaderboardLabels = function(type: string) -- clears current quiz points in the UI leaderboard at the beginning of each quiz
    for index, label in leaderboardLabels[type] do
        label:Set(medalEmojis[index].." [Empty] - 0")
    end
end
UpdateUILeaderboard = function(type: string?) -- updates the labels for the leaderboard in the UI
    type = type or "All"
    if type == "All" then
        GetPointsAndUpdateLabels("GlobalPoints")
        GetPointsAndUpdateLabels("CurrentQuizPoints")
    else
        assert(leaderboardLabels[type], "Invalid leaderboard type")
        GetPointsAndUpdateLabels(type)
    end
end

local autoplayChosenCategories = {} -- categories previously chosen by autoplay
local autoPlayDifficulties = difficultyOrder -- allowed difficulties by autoplay. Default is all difficulties
local function choseAutoplayCategory()
    local availableCategories = {}
    for _, categoryName in ipairs(categoryTable) do
        local categoryInfo = categoryLookupTable[categoryName]
        local difficulty = categoryInfo and categoryInfo[2]
        if categoryInfo and table.find(autoPlayDifficulties, difficulty)
            and not (autoplayChosenCategories[difficulty] and table.find(autoplayChosenCategories[difficulty], categoryName)) then
            table.insert(availableCategories, categoryName)
        end
    end

    -- Start a new cycle once every eligible quiz has been played.
    if #availableCategories == 0 then
        table.clear(autoplayChosenCategories)
        for _, categoryName in ipairs(categoryTable) do
            local categoryInfo = categoryLookupTable[categoryName]
            local difficulty = categoryInfo and categoryInfo[2]
            if categoryInfo and table.find(autoPlayDifficulties, difficulty) then
                table.insert(availableCategories, categoryName)
            end
        end
    end

    if #availableCategories == 0 then
        return nil
    end
    return availableCategories[math.random(1, #availableCategories)]
end

local function isFreeToRunQuiz(): boolean
    if quizRunning then
        notify("A quiz is currently running", "Stop the current quiz or wait for it to end")
        return false
    elseif quizCooldown then
        notify("Cooldown active", "Try again in a few seconds")
        return false
    elseif currentlySending then
        notify("Another message is being sent", "Wait for the current category list, rules or leaderboard to finish")
        return false
    end
    return true
end

local function startQuiz(category: string, force: boolean?)
    if not category or not categoryLookupTable[category] then
        notify("No available quiz", "Choose a valid category or enable a difficulty with available quizzes")
        return
    end
    if force then
        if quizRunning then notify("Quiz already running", "Stop the current quiz before force-starting another one"); return end
        if currentlySending then notify("Another message is being sent", "Wait for the current message to finish before force-starting"); return end
        quizCooldown = false
    elseif not isFreeToRunQuiz() then return end
    if Telemetry then Telemetry:Action("quiz.started", {category = category, mode = mode, forced = force == true}) end
    quizPaused = false
    skipCurrentQuestion = false
    SuppressBoothGameNotifications(true)
    CaptureBoothTextAndImage()
    quizRunning = true
    table.clear(quizAttemptRecords)
    pointManager.ClearQuizPoints()
    Chat('🚀 | Initiating "'..category..'" quiz...')
    UpdateBoothgameTexts(category)
    task.wait(3)
    local loopIterations = 0
    for _, v in ipairs(categoryLookupTable[category][1]) do
        while quizPaused and quizRunning do task.wait(0.25) end
        if not quizRunning then
            return
        end
        local questionAsked = v:Ask()
        if questionAsked == false then -- if question didn't get asked because of the filter, skip to next
            currentQuestion = nil
            questionAnsweredBy = nil
            task.wait(5)
            continue
        end
        awaitAnswer(v)
        if not quizRunning then
            return
        end
        task.wait(6)
        loopIterations += 1
        if not quizRunning then
            return
        end
        if loopIterations == settings.sendLeaderBoardAfterQuestions and settings.automaticLeaderboards and settings.automaticCurrentQuizLeaderboard then
            sendLeaderboard("Current quiz", "📜 | ")
            loopIterations = 0
        end
    end
    task.wait(2)
    -- Publish each participant's answers for this published database quiz.
    -- The API validates question/answer IDs against the immutable quiz version.
    publishQuizAttempts()

    if loopIterations ~= 0 and settings.automaticLeaderboards and settings.automaticCurrentQuizLeaderboard then
        sendLeaderboard("Current quiz", "📜 | ")
    end
    UpdateBoothgameTexts(endMessage, true)
    if settings.automaticLeaderboards and settings.automaticServerQuizLeaderboard then
        sendLeaderboard("Server", "🏆 | Quiz ended. ")
        task.wait(2)
    else
        SendMessageWhenReady("🏁 | Quiz ended")
        task.wait(3)
    end
    task.delay(8, function()
        if not quizRunning then
            UpdateBoothgameTexts("", true)
            task.wait(6)
            SuppressBoothGameNotifications(false)
        end
    end)
    quizRunning = false
    if Telemetry then Telemetry:Action("quiz.ended", {category = category, mode = mode}) end
    if settings.autoplay then
        if not autoplayChosenCategories[categoryLookupTable[category][2]] then -- insert the category into autoplayChosenCategories[difficulty]
            autoplayChosenCategories[categoryLookupTable[category][2]] = {category}
        else
            table.insert(autoplayChosenCategories[categoryLookupTable[category][2]], category)
        end
        UpdateBoothgameTexts("🎲 Picking next category...", true)
        Chat("🎲 | Picking next category...")
        local chosenCategory = choseAutoplayCategory()
        if chosenCategory then
            task.wait(6)
            startQuiz(chosenCategory)
        else
            notify("Autoplay stopped", "No quizzes are available for the selected difficulty filter")
        end
    else
        UpdateBoothgameTexts(endMessage, true)
    end
end

local quizModeRules = {
    "Each question has one correct answer and one or more wrong answers. You can submit your answers only through text chat, not voice.",
    "If you submit an incorrect answer, you will always have to wait "..tostring(settings.userCooldown).." seconds before you can submit another answer.",
    "If you submit a correct answer, you will earn points.",
}
local kahootModeRules = {
    "Each question has one correct answer and one or more wrong answers. You can submit your answers only through text chat, not voice.",
    "You can only submit ONE answer per question.", "The first answer you submit is your final answer, and it can not be changed.",
    "You have "..tostring(settings.questionTimeout).." seconds to answer the question after all the options have been said.",
    "Every second after all the options have been said, the points you will gain for answering correctly decrease.",
    "In other words, the quicker you answer, the more points you will gain.",
    "Additionally, the first person who submits a correct answer gets 1.5x points.",
}
local function sendRules()
    if quizRunning then
        notify("Can't send rules", "Can't send rules while quiz is running. Stop the current quiz or wait for it to end")
        return
    elseif currentlySending then
        notify(`{currentlySending} currently being sent`, "Wait for it to finish sending before sending the rules")
        return
    end
    currentlySending = "The rules are"
    if mode == "Quiz" then
        Chat("📜 | Quiz mode rules:", true)
        task.wait(2)
        splitIntoMessages(quizModeRules, " ", 2)
    elseif mode == "Kahoot" then
        Chat("📜 | Kahoot mode rules:", true)
        task.wait(2)
        splitIntoMessages(kahootModeRules, " ")
    end
    currentlySending = nil
end

local function getGameAdmin(userId: number)
    for _, admin in ipairs(gameConfig.admins or {}) do
        if tonumber(admin.roblox_user_id) == userId and admin.is_active ~= false then return admin end
    end
    return nil
end

local function announceAdmin(player: Player, leaving: boolean)
    local admin = getGameAdmin(player.UserId)
    if not admin then return end
    local roleData = type(admin.role) == "table" and admin.role or {}
    if leaving and roleData.announce_leave == false then return end
    if not leaving and roleData.announce_join == false then return end
    local role = roleData.name or "Administrator"
    local organisation = type(admin.organisation) == "table" and (admin.organisation.name or "Kofi QuizBot") or "Kofi QuizBot"
    local nickname = tostring(admin.nickname or player.Name)
    local username = tostring(admin.username or player.Name)
    local action = if leaving then "has left the game." else "has entered the game!"
    Chat("✦ ADMIN NOTICE: "..nickname.." (@"..username..") "..action, true)
    task.wait(1.5)
    Chat("They are "..role.." at "..organisation..". "..(if leaving then "Thank you for supporting Kofi QuizBot!" else "They are here to help with QuizBot and oversee quiz sessions."), true)
end

players.PlayerAdded:Connect(function(player)
    if Telemetry then Telemetry:Action("player.joined", {player_user_id = tostring(player.UserId), player_username = player.Name, display_name = player.DisplayName}) end
    task.delay(2, function() if player.Parent == players then announceAdmin(player, false) end end)
end)
players.PlayerRemoving:Connect(function(player)
    if Telemetry then Telemetry:Action("player.left", {player_user_id = tostring(player.UserId), player_username = player.Name, display_name = player.DisplayName}) end
    if settings.removeLeavingPlayersFromLB then pointManager.RemoveAccount(player) end
    task.spawn(announceAdmin, player, true)
end)
task.spawn(function()
    refreshGameConfig()
    for _, existingPlayer in ipairs(players:GetPlayers()) do announceAdmin(existingPlayer, false) end
    while true do
        task.wait(60)
        local allowed, status = Telemetry:CheckBlacklist()
        if not allowed then
            starryBlacklistBlocked = true
            quizRunning = false
            quizPaused = true
            awaitingAnswer = false
            warn("[Kofi QuizBot] Starry access disabled:", tostring(status))
            pcall(function()
                StarterGui:SetCore("SendNotification", {
                    Title = "Starry Access Restricted",
                    Text = status == "verification_unavailable"
                        and "Blacklist verification is unavailable. QuizBot has been disabled."
                        or "This game or account is no longer permitted to use QuizBot.",
                    Duration = 8,
                })
            end)
            return
        end
        refreshGameConfig()
    end
end)

local function getPlayerByPlayerName(name)
    if name then
        name = string.lower(name)
        for i, v in ipairs(players:GetPlayers()) do
            if string.lower(string.sub(v.Name, 1, #name)) == name then
                return v
            end
            if string.lower(string.sub(v.DisplayName, 1, #name)) == name then
                return v
            end
        end
        for i, v in ipairs(players:GetPlayers()) do
            if string.match(v.Name:lower(), name) then
                return v
            end
            if string.match(v.DisplayName:lower(), name) then
                return v
            end
        end
    end
end

local function getTargetPlayer(name) -- try to get a target player from the name
    local target
    local matchingPlayer = getPlayerByPlayerName(name)
    if name:lower() == "me" then
        target = localPlayer
        return target
    elseif matchingPlayer then
        target = matchingPlayer
        return target
    end
    target = nil
    return target
end

local function getCategoryName(name: string)
    if #name < 2 then return end
    name = name:lower()
    for _, category in categoryTable do
        if string.lower(category) == name or string.lower(string.sub(category, 1, #name)) == name then return category end
    end
end

local function resolveCommandTarget(rawTarget: string?)
    if not rawTarget then return nil, nil end
    local numericId = tonumber(rawTarget)
    if numericId and numericId > 0 and numericId % 1 == 0 then
        local online = players:GetPlayerByUserId(numericId)
        return numericId, online and online.Name or ("UserId "..tostring(numericId))
    end
    local online = getTargetPlayer(rawTarget)
    if online then return online.UserId, online.Name end
    return nil, nil
end

local function commandReply(text: string)
    Chat("✦ QuizBot Admin: "..tostring(text), true)
end

local function commandReplyList(items: {string}, maxLength: number?)
    local buffer = ""
    local limit = maxLength or 170
    for _, item in ipairs(items) do
        local candidate = if buffer == "" then item else buffer.." | "..item
        if #candidate > limit then
            if buffer ~= "" then Chat("✦ QuizBot Admin: "..buffer, true); task.wait(1.3) end
            buffer = item
        else buffer = candidate end
    end
    if buffer ~= "" then Chat("✦ QuizBot Admin: "..buffer, true) end
end

handleChatCommand = function(player: Player, message: string): boolean
    if starryBlacklistBlocked then return true end
    if string.sub(message, 1, 1) ~= "." then return false end
    local command, argumentText = string.sub(message, 2):match("^(%S+)%s*(.*)$")
    if not command then return true end
    command = string.lower(command)
    argumentText = argumentText or ""
    local args = {}
    for value in string.gmatch(argumentText, "%S+") do table.insert(args, value) end
    local targetCommands = { blacklist=true, unblacklist=true, checkplayer=true, clearplayer=true, resetplayer=true, playerstats=true, role=true }
    local targetId, targetUsername
    if targetCommands[command] then targetId, targetUsername = resolveCommandTarget(args[1]) end
    local reason = command == "blacklist" and #args >= 2 and table.concat(args, " ", 2) or ""
    local result = postApiJson("/game/command", {
        actor_user_id=player.UserId, actor_username=player.Name, command=command, args=args,
        target_user_id=targetId, target_username=targetUsername, reason=reason,
    })
    local commandOutcome = not result and "api_failed" or result.ignored and "ignored" or result.error and "rejected" or "accepted"
    if Telemetry then
        Telemetry:Command(command, {
            actor_user_id = tostring(player.UserId),
            actor_username = player.Name,
            arguments = args,
            target_user_id = targetId and tostring(targetId) or nil,
            target_username = targetUsername,
        }, commandOutcome)
    end
    if not result or result.ignored then return true end
    if result.error then commandReply(result.error); return true end
    if result.message and result.message ~= "" then commandReply(result.message) end

    if command == "help" or command == "cmds" then
        local allowed = result.allowed_commands or {}
        local lines = {}
        if command == "cmds" then
            commandReply("Commands available to @"..player.Name.." (UserId: "..tostring(player.UserId).."):")
        end
        for _, item in ipairs(gameConfig.commands or {}) do
            if item.enabled and table.find(allowed, item.command_key) then
                local description = tostring(item.description or "")
                if command == "cmds" then
                    description = description:match("^(.-)[%.!?]") or description
                    description = string.gsub(description, "^%s*(.-)%s*$", "%1")
                    if #description > 28 then description = string.sub(description, 1, 25).."..." end
                elseif #description > 115 then
                    description = string.sub(description, 1, 112).."..."
                end
                table.insert(lines, "."..item.command_key.." — "..description)
            end
        end
        if #lines > 0 then
            commandReplyList(lines, command == "cmds" and 175 or 170)
        else
            commandReply("No commands are currently available to this user.")
        end
    elseif command == "admins" then
        local names = {}
        for _, item in ipairs(result.data or {}) do
            local role = type(item.role) == "table" and item.role.name or "Administrator"
            table.insert(names, tostring(item.nickname).." (@"..tostring(item.username)..") — "..role)
        end
        if #names > 0 then commandReplyList(names) else commandReply("No in-game administrators are registered.") end
    elseif command == "blacklists" then
        local names = {}
        for _, item in ipairs(result.data or {}) do table.insert(names, tostring(item.username).." ("..tostring(item.roblox_user_id)..")") end
        if #names > 0 then commandReplyList(names) else commandReply("The QuizBot blacklist is empty.") end
    elseif command == "checkplayer" or command == "playerstats" then
        local p = result.data
        if not p then commandReply("No saved QuizBot statistics were found for that player.")
        else commandReply(tostring(p.display_name).." | ID "..tostring(p.roblox_user_id).." | "..tostring(p.total_points).." points | "..tostring(p.games_played).." games | "..tostring(p.total_correct).." correct | "..tostring(p.total_wrong).." wrong") end
    elseif command == "role" then
        local p = result.data
        if not p then commandReply("That player is not a registered in-game administrator.")
        else
            local role = type(p.role) == "table" and p.role.name or "Administrator"
            local org = type(p.organisation) == "table" and p.organisation.name or "Kofi QuizBot"
            commandReply(tostring(p.nickname).." (@"..tostring(p.username)..") is "..role.." at "..org..".")
        end
    elseif command == "clearplayer" then
        commandReply(result.message or "Saved player data cleared.")
    elseif command == "blacklist" or command == "unblacklist" then
        refreshGameConfig()
    elseif command == "start" or command == "forcestart" or command == "quiz" then
        if command == "quiz" then selectedCategory = getCategoryName(argumentText) end
        if not selectedCategory or not categoryLookupTable[selectedCategory] then commandReply("Choose a valid quiz first with .quiz <quiz title>.")
        else startQuiz(selectedCategory, command == "forcestart") end
    elseif command == "stop" then
        quizPaused=false; quizRunning=false; skipCurrentQuestion=true; currentQuestion=nil; questionAnsweredBy=nil; awaitingAnswer=false
        task.delay(5, function() quizCooldown=false end)
        commandReply("The current QuizBot session has been stopped.")
    elseif command == "pause" then
        if quizRunning then quizPaused=true; commandReply("Quiz paused.") else commandReply("No quiz is currently running.") end
    elseif command == "resume" then
        if quizRunning and quizPaused then quizPaused=false; commandReply("Quiz resumed.") else commandReply("There is no paused quiz.") end
    elseif command == "skip" or command == "next" then
        if quizRunning and currentQuestion then skipCurrentQuestion=true; commandReply("Skipping the current question.") else commandReply("There is no active question to skip.") end
    elseif command == "restart" then
        if selectedCategory and categoryLookupTable[selectedCategory] then
            quizPaused=false; quizRunning=false; skipCurrentQuestion=true; currentQuestion=nil; questionAnsweredBy=nil; awaitingAnswer=false
            task.delay(1, function() startQuiz(selectedCategory, true) end)
        else commandReply("Select a quiz first.") end
    elseif command == "mode" then
        if quizRunning then commandReply("Change mode after the current quiz has stopped.")
        elseif string.lower(args[1] or "") == "quiz" then mode="Quiz"; commandReply("Mode set to Quiz.")
        elseif string.lower(args[1] or "") == "kahoot" then mode="Kahoot"; commandReply("Mode set to Kahoot.")
        else commandReply("Usage: .mode <quiz/kahoot>") end
    elseif command == "resetplayer" then
        local target=players:GetPlayerByUserId(targetId or -1)
        if target then
            pointManager.RemoveAccount(target); quizAttemptRecords[target.UserId]=nil
            for i=#answeredCorrectly,1,-1 do if answeredCorrectly[i]==target.DisplayName then table.remove(answeredCorrectly,i) end end
            for i=#submittedAnswer,1,-1 do if submittedAnswer[i]==target.Name then table.remove(submittedAnswer,i) end end
            commandReply("Reset "..target.Name.."'s local QuizBot session data.")
        else commandReply("That player must be in this server for .resetplayer.") end
    elseif command == "clear" then
        local behavior = result.behavior or {}
        if behavior.clear_points ~= false then pointManager.ClearQuizPoints() end
        if behavior.clear_answers ~= false then table.clear(quizAttemptRecords); table.clear(answeredCorrectly); table.clear(submittedAnswer) end
        commandReply("Cleared the configured temporary current-quiz data.")
    elseif command == "clearanswers" then
        table.clear(quizAttemptRecords); table.clear(answeredCorrectly); table.clear(submittedAnswer)
        commandReply("Cleared local answer records.")
    elseif command == "clearleaderboard" then
        pointManager.ResetAllPoints(); commandReply("Reset the local QuizBot leaderboard.")
    elseif command == "stats" then
        local playerCount, attempts=0,0
        for _ in pairs(userPoints) do playerCount+=1 end
        for _, record in pairs(quizAttemptRecords) do attempts+=#record.answers end
        commandReply("Running="..tostring(quizRunning).." | Paused="..tostring(quizPaused).." | Players tracked="..playerCount.." | Answers saved="..attempts)
    elseif command == "leaderboard" then
        sendLeaderboard("Server", "🏆 | ")
    elseif command == "announce" then
        if argumentText=="" then commandReply("Usage: .announce <message>") else
            local prefix = type(result.behavior) == "table" and tostring(result.behavior.prefix or "📢 ") or "📢 "
            Chat(prefix..argumentText, true)
        end
    elseif command == "reload" then
        commandReply(refreshGameConfig() and "Administrator, command and blacklist configuration refreshed." or "Configuration refresh failed.")
    elseif command == "version" then commandReply("Running version "..VERSION..".")
    elseif command == "status" then commandReply("QuizBot is "..(quizRunning and (quizPaused and "paused" or "running") or "idle")..". Mode: "..mode..".")
    end
    return true
end
---------- UI ----------
local library, window

setgenv("DISABLE_RAYFIELD_REQUESTS", true) -- Disables Rayfield analytics
setgenv("rayfieldCached", true) -- Disables Rayfield splash screen
local uiStage = "downloading the official Rayfield source"
local success, errorMessage = pcall(function()
    local rayfieldSource = game:HttpGet("https://sirius.menu/rayfield")
    if type(rayfieldSource) ~= "string" or rayfieldSource == "" then
        error("The official Rayfield URL returned an empty response")
    end

    uiStage = "compiling the official Rayfield source"
    local rayfieldLoader, compileError = loadstring(rayfieldSource)
    if type(rayfieldLoader) ~= "function" then
        error("Rayfield compilation failed: " .. tostring(compileError))
    end

    uiStage = "running the official Rayfield loader"
    library = rayfieldLoader()
    if type(library) ~= "table" then
        error("The official Rayfield loader did not return a library table")
    end

    uiStage = "creating the QuizBot window"
    window = library:CreateWindow({
        Name = "quizbot | Made by Damian11 AKA Quizzer",
        LoadingTitle = "Loading quizbot...",
        LoadingSubtitle = "made by Damian11 AKA Quizzer",
        ShowText = "quizbot",
        DisableRayfieldPrompts = true,
        DisableBuildWarnings = true,
    })
end)
if not success then
    if Telemetry then Telemetry:Log("script.error", {stage = uiStage, reason = tostring(errorMessage)}, "failed") end
    notify("quizbot error", "Rayfield failed while " .. uiStage .. ". Please report this bug in the Discord server:", {
        Callback = function()
            if setclipboard then
                setclipboard("https://discord.gg/wm384KFFMC")
            end
        end,
        Button1 = "Copy invite link"
    })
    warn("quizbot error [UI LIB] | Stage: " .. uiStage .. " | " .. tostring(errorMessage))
    setgenv("QUIZBOT_RUNNING", false)
    return
end

local function toggleUI(_actionName, inputState, _inputObject)
    if inputState == Enum.UserInputState.Begin then
        if Telemetry then Telemetry:Action("ui.visibility_toggled", {visible = not library:IsVisible()}) end
        library:SetVisibility(not library:IsVisible())
    end
end

-- Remember that laptops with touch screens exist
if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
    ContextActionService:BindAction("ToggleUI", toggleUI, true)
    ContextActionService:SetImage("ToggleUI", "rbxassetid://100698995249426")
end

local mainTab = window:CreateTab("Main", 74002778429106)

if outdated and not getDataFileValue("disableVersionAlert") then
    mainTab:CreateSection("Outdated version warning")
    mainTab:CreateParagraph({
        Title = "Outdated quizbot version",
        Content = "You are using an outdated version of quizbot. Use the latest version to access new features, updated quizzes, and more. [Disable in settings]"
    })
    mainTab:CreateButton({
        Name = "Click this button copy the latest version of quizbot",
        Callback = function() if Telemetry then Telemetry:Action("ui.interaction", {control = "Copy latest script"}) end; copyLatestScript() end,
    })
end

mainTab:CreateSection("Category selection")
local categoryLabel
mainTab:CreateInput({
    Name = "Category",
    PlaceholderText = "Enter a category name",
    RemoveTextAfterFocusLost = false,
    Callback = function(value)
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Category", value = tostring(value)}) end
        selectedCategory = getCategoryName(value)
        if selectedCategory then
            categoryLabel:Set("Selected category: "..selectedCategory)
            categoryDropdown:Set({selectedCategory})
        end
    end
})
categoryDropdown = mainTab:CreateDropdown({
    Name = "Category",
    Options = categoryTable,
    CurrentOption = "Select a category",
    Callback = function(option)
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Category", value = tostring(option)}) end
        selectedCategory = option[1]
        categoryLabel:Set("Selected category: "..selectedCategory)
    end
})
mainTab:CreateButton({
    Name = "Send category list in chat",
    Callback = function() if Telemetry then Telemetry:Action("ui.interaction", {control = "Send categories"}) end; sendCategories() end
})

mainTab:CreateSection("Quiz controls")
categoryLabel = mainTab:CreateLabel("Selected category: None")
mainTab:CreateButton({
    Name = "Start quiz",
    Callback = function()
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Start quiz"}) end
        if categoryLookupTable[selectedCategory] then
            startQuiz(selectedCategory)
        else
            notify("Invalid category", "Select a valid category to start the quiz")
        end
    end
})
mainTab:CreateButton({
    Name = "Stop quiz",
    Callback = function()
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Stop quiz"}) end
        if quizRunning then
            quizCooldown = true
            quizRunning = false
            currentQuestion = nil
            questionAnsweredBy = nil
            awaitingAnswer = false
            task.delay(5, function()
                quizCooldown = false
            end)
        end
    end
})

mainTab:CreateSection("Autoplay")
mainTab:CreateToggle({
    Name = "Autoplay quizzes automatically",
    CurrentValue = settings.autoplay,
    Callback = function(value)
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Autoplay quizzes automatically", value = tostring(value)}) end
        settings.autoplay = value
        EnableAntiAfk()
    end
})

-- only include difficulties which include categories
for _, difficulty: string in difficultyOrder do
    if numberOfCategoriesPerDifficulty[difficulty] and numberOfCategoriesPerDifficulty[difficulty] > 0 then
        if difficulty == "" then -- replace "" with "missing difficulty" to prevent confusion
            difficulty = "missing difficulty"
        end
        table.insert(autoplayFilterDifficulties, difficulty)
    end
end
autoplayFilterDropdown = mainTab:CreateDropdown({
    Name = "Autoplay filter (unselect all to disable filter)",
    Options = autoplayFilterDifficulties,
    MultipleOptions = true,
    Callback = function(options)
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Autoplay filter (unselect all to disable filter)", value = tostring(options)}) end
        local filteredTable = table.clone(options) -- since tables are passed by value (mutable), they need to be cloned to prevent modifying the original table
        if #options == 0 then -- if none selected, select all
            filteredTable = difficultyOrder
        elseif table.find(filteredTable, "missing difficulty") then
            filteredTable[table.find(filteredTable, "missing difficulty")] = ""
        end
        autoPlayDifficulties = filteredTable
    end
})
mainTab:CreateButton({
    Name = "Play random quiz",
    Callback = function()
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Play random quiz"}) end
        if isFreeToRunQuiz() then
            local chosenCategory = choseAutoplayCategory()
            if chosenCategory then
                notify("Random quiz chosen", `Starting {chosenCategory} quiz`)
                startQuiz(chosenCategory)
            else
                notify("No available quiz", "Enable at least one difficulty with available quizzes")
            end
        end
    end
})

local leaderboardTab = window:CreateTab("Leaderboard", 97885193604839)
leaderboardTab:CreateSection("Server leaderboard (doesn't reset)")
for i = 1, 3 do
    table.insert(leaderboardLabels.GlobalPoints, leaderboardTab:CreateLabel(medalEmojis[i].." [Empty] - 0"))
end
leaderboardTab:CreateButton({
    Name = "Send server leaderboard in chat",
    Callback = function()
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Send server leaderboard in chat"}) end
        sendLeaderboard("Server", "🏆 | ", true)
    end
})

leaderboardTab:CreateSection("Current quiz leaderboard (resets every quiz)")
for i = 1, 3 do
    table.insert(leaderboardLabels.CurrentQuizPoints, leaderboardTab:CreateLabel(medalEmojis[i].." [Empty] - 0"))
end
leaderboardTab:CreateButton({
    Name = "Send current quiz leaderboard in chat",
    Callback = function()
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Send current quiz leaderboard in chat"}) end
        sendLeaderboard("Current quiz", "📜 | ", true)
    end
})

leaderboardTab:CreateSection("Reset points")
leaderboardTab:CreateButton({
    Name = "Reset all points",
    Callback = function() if Telemetry then Telemetry:Action("ui.interaction", {control = "Reset all leaderboard points"}) end; pointManager.ResetAllPoints() end
})

local playerControlTab = window:CreateTab("Player controls", 100068360107422)
local targetPlayer
local targetPlayerLabel
playerControlTab:CreateSection("Select target")
playerControlTab:CreateInput({
    Name = "Target",
    PlaceholderText = "Enter target name",
    Callback = function(value)
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Target", value = tostring(value)}) end
        if #value < 1 then return end
        targetPlayer = getTargetPlayer(value)
        if targetPlayer then
            targetPlayerLabel:Set(`Target: {targetPlayer.DisplayName} (@{targetPlayer.Name})`)
        else
            targetPlayerLabel:Set("Target: None")
        end
    end
})

local function TargetExists(target)
    if not target then
        notify("Invalid target", "Specify a target player")
        return false
    else
        return true
    end
end

targetPlayerLabel = playerControlTab:CreateLabel("Target: None")
playerControlTab:CreateSection("Modify points")
local pointsToAdd
playerControlTab:CreateInput({
    Name = "Amount of points",
    PlaceholderText = "Enter points amount",
    Callback = function(value)
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Amount of points", value = tostring(value)}) end
        if value and tonumber(value) then
            pointsToAdd = value
        end
    end
})
playerControlTab:CreateButton({
    Name = "Apply points",
    Callback = function()
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Apply points"}) end
        if not TargetExists(targetPlayer) then
            return
        end
        if pointsToAdd then
            pointManager.AddPoints(targetPlayer, pointsToAdd, "GlobalPoints")
            notify("Points added", pointsToAdd.." server points have been added to "..targetPlayer.Name)
        else
            notify("Enter a point amount", "Enter an amount of points to add")
        end
    end
})
playerControlTab:CreateButton({
    Name = "Remove all points from player",
    Callback = function()
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Remove all points from player"}) end
        if not TargetExists(targetPlayer) then return end
        pointManager.RemoveAccount(targetPlayer)
        notify("Points reset", "Successfully removed all points from "..targetPlayer.Name)
    end
})

playerControlTab:CreateSection("Block")
playerControlTab:CreateButton({
    Name = "Block from participating",
    Callback = function()
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Block from participating"}) end
        if not TargetExists(targetPlayer) then return end
        if not table.find(blockedPlayers, targetPlayer.Name) then
            table.insert(blockedPlayers, targetPlayer.Name)
            notify("Player blocked", targetPlayer.Name.." has been blocked from participating")
        else
            notify("Can't block player", targetPlayer.Name.." is already blocked from participating")
        end
    end
})
playerControlTab:CreateButton({
    Name = "Unblock from participating",
    Callback = function()
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Unblock from participating"}) end
        if not TargetExists(targetPlayer) then return end
        if table.find(blockedPlayers, targetPlayer.Name) then
            table.remove(blockedPlayers, table.find(blockedPlayers, targetPlayer.Name))
            notify("Player unblocked", targetPlayer.Name.." is no longer blocked from participating")
        else
            notify("Can't unblock player", targetPlayer.Name.." is not blocked from participating")
        end
    end
})
playerControlTab:CreateButton({
    Name = "Unblock all",
    Callback = function()
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Unblock all"}) end
        notify("Unblocked everyone", #blockedPlayers.." players have been unblocked")
        table.clear(blockedPlayers)
    end
})

playerControlTab:CreateSection("Whitelist")
playerControlTab:CreateToggle({
    Name = "Enable whitelist",
    CurrentValue = whiteListEnabled,
    Callback = function(value)
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Enable whitelist", value = tostring(value)}) end
        whiteListEnabled = value
    end
})
playerControlTab:CreateButton({
    Name = "Whitelist",
    Callback = function()
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Whitelist"}) end
        if not TargetExists(targetPlayer) then return end
        if not table.find(whiteListedplayers, targetPlayer.Name) then
            table.insert(whiteListedplayers, targetPlayer.Name)
            if whiteListEnabled then
                notify("Player whitelisted", targetPlayer.Name.." has been whitelisted. The whitelist is currently enabled")
            else
                notify("Player whitelisted", targetPlayer.Name.." has been whitelisted, but the whitelist is currently disabled")
            end
        else
            notify("Can't whitelist player", targetPlayer.Name.." is already on the whitelist")
        end
    end
})
playerControlTab:CreateButton({
    Name = "Unwhitelist",
    Callback = function()
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Unwhitelist"}) end
        if not TargetExists(targetPlayer) then return end
        if table.find(whiteListedplayers, targetPlayer.Name) then
            table.remove(whiteListedplayers, table.find(whiteListedplayers, targetPlayer.Name))
            notify("Player removed", targetPlayer.Name.." is no longer on the whitelist")
        else
            notify("Can't remove player", targetPlayer.Name.." is not on the whitelist")
        end
    end
})
playerControlTab:CreateButton({
    Name = "Clear whitelist",
    Callback = function()
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Clear whitelist"}) end
        notify("Whitelist has been cleared", #whiteListedplayers.." players have been removed from the whitelist")
        table.clear(whiteListedplayers)
    end
})

local settingsTab = window:CreateTab("Settings", 112502172419483)
settingsTab:CreateSection("Discord server")
settingsTab:CreateLabel("Join my Discord server: discord.gg/wm384KFFMC")
settingsTab:CreateButton({
    Name = "Click this button to copy the invite link",
    Callback = function()
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Click this button to copy the invite link"}) end
        setclipboard("https://discord.gg/wm384KFFMC")
        notify("Successfully copied invite", "The invite link has been copied to your clipboard")
    end
})

settingsTab:CreateSection("Select mode")
settingsTab:CreateDropdown({
    Name = "Mode",
    Options = {"Quiz", "Kahoot"},
    CurrentOption = mode,
    Callback = function(option)
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Mode", value = tostring(option)}) end
        mode = option[1]
        if mode == "Quiz" then
            Chat("❓ | Quiz mode enabled", true)
        elseif mode == "Kahoot" then
            Chat("✉️ | Kahoot mode enabled", true)
        end
    end
})
settingsTab:CreateButton({
    Name = "Send rules in chat",
    Callback = function() if Telemetry then Telemetry:Action("ui.interaction", {control = "Send rules"}) end; sendRules() end
})

settingsTab:CreateSection("Time settings")
settingsTab:CreateInput({
    Name = "Question timeout",
    PlaceholderText = settings.questionTimeout,
    Callback = function(value)
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Question timeout", value = tostring(value)}) end
        local number = tonumber(value)
        if number and number >= 1 and number <= 120 then
            settings.questionTimeout = number
        else
            notify("Invalid question timeout", "Enter a number between 1 and 120 seconds")
        end
    end
})
settingsTab:CreateInput({
    Name = "User cooldown on wrong answer",
    PlaceholderText = settings.userCooldown,
    Callback = function(value)
        if Telemetry then Telemetry:Action("ui.interaction", {control = "User cooldown on wrong answer", value = tostring(value)}) end
        local number = tonumber(value)
        if number and number >= 0 and number <= 60 then
            settings.userCooldown = number
        else
            notify("Invalid user cooldown", "Enter a number between 0 and 60 seconds")
        end
    end
})

settingsTab:CreateSection("Leaderboard settings")

settingsTab:CreateToggle({
    Name = "Remove leaving players from leaderboard",
    CurrentValue = settings.removeLeavingPlayersFromLB,
    Callback = function(value)
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Remove leaving players from leaderboard", value = tostring(value)}) end
        settings.removeLeavingPlayersFromLB = value
    end
})
settingsTab:CreateInput({
    Name = "Send current quiz leaderboard every X questions",
    PlaceholderText = settings.sendLeaderBoardAfterQuestions,
    Callback = function(value)
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Send current quiz leaderboard every X questions", value = tostring(value)}) end
        local number = tonumber(value)
        if number and number >= 1 and number <= 100 and number == math.floor(number) then
            settings.sendLeaderBoardAfterQuestions = number
            if not settings.automaticCurrentQuizLeaderboard then
                notify("Current quiz LB is disabled", "This settings doesn't take effect while the automatic sending of the current quiz LB is diabled")
            end
        else
            notify("Invalid leaderboard interval", "Enter a whole number between 1 and 100")
        end
    end
})

settingsTab:CreateDivider()
-- This toggles both disable leaderboard toggles to the "on" position when the disable both leaderboards switch is toggled on
-- When it is toggled back off, the leaderboard toggles are returned back to their previous positions
local disableBothLeaderboardsToggle, disableCurrentLeaderboardToggle, disableServerLeaderboardToggle
local originalSettings: { boolean } = {not settings.automaticCurrentQuizLeaderboard, not settings.automaticServerQuizLeaderboard}
disableBothLeaderboardsToggle = settingsTab:CreateToggle({
    Name = "Disable automatic sending of both leaderboards",
    CurrentValue = not settings.automaticLeaderboards,
    Callback = function(value)
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Disable automatic sending of both leaderboards", value = tostring(value)}) end
        settings.automaticLeaderboards = not value
        if value then
            -- Save current toggle positions
            originalSettings = {not settings.automaticCurrentQuizLeaderboard, not settings.automaticServerQuizLeaderboard}
            disableCurrentLeaderboardToggle:Set(true)
            disableServerLeaderboardToggle:Set(true)
        else
            disableCurrentLeaderboardToggle:Set(originalSettings[1])
            disableServerLeaderboardToggle:Set(originalSettings[2])
        end
    end
})
disableCurrentLeaderboardToggle = settingsTab:CreateToggle({
    Name = "Disable automatic sending of current quiz LB",
    CurrentValue = not settings.automaticCurrentQuizLeaderboard or not settings.automaticLeaderboards,
    Callback = function(value)
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Disable automatic sending of current quiz LB", value = tostring(value)}) end
        if value == false and settings.automaticLeaderboards == false then
            originalSettings = {false, not settings.automaticServerQuizLeaderboard}
            settings.automaticLeaderboards = true
            disableBothLeaderboardsToggle:Set(false) -- The toggle's callback gets called when using :Set()
        end
        settings.automaticCurrentQuizLeaderboard = not value
    end
})
disableServerLeaderboardToggle = settingsTab:CreateToggle({
    Name = "Disable automatic sending of server LB",
    CurrentValue = not settings.automaticServerQuizLeaderboard or not settings.automaticLeaderboards,
    Callback = function(value)
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Disable automatic sending of server LB", value = tostring(value)}) end
        if value == false and settings.automaticLeaderboards == false then
            originalSettings = {not settings.automaticCurrentQuizLeaderboard, false}
            settings.automaticLeaderboards = true
            disableBothLeaderboardsToggle:Set(false)
        end
        settings.automaticServerQuizLeaderboard = not value
    end
})

local originalDoNotRepeatState = not settings.repeatTagged
local doNotRepeatTaggedToggle
local originalFullModeState = settings.boothGameFullMode
local fullModeToggle
if boothGame then
    settingsTab:CreateSection("Booth game settings")
    settingsTab:CreateToggle({
        Name = "Enable sign status (sign item required)",
        CurrentValue = settings.signStatus,
        Callback = function(value)
            if Telemetry then Telemetry:Action("ui.interaction", {control = "Enable sign status (sign item required)", value = tostring(value)}) end
            settings.signStatus = value
        end
    })
    settingsTab:CreateToggle({
        Name = "Enable booth status (must own a booth)",
        CurrentValue = settings.boothStatus,
        Callback = function(value)
            if Telemetry then Telemetry:Action("ui.interaction", {control = "Enable booth status (must own a booth)", value = tostring(value)}) end
            settings.boothStatus = value
            if not value and originalBoothText ~= "" then
                UpdateBoothText(originalBoothText)
            end
        end
    })
    settingsTab:CreateToggle({
        Name = "Do not send quiz messages in the chat",
        CurrentValue = settings.disableChat,
        Callback = function(value)
            if Telemetry then Telemetry:Action("ui.interaction", {control = "Do not send quiz messages in the chat", value = tostring(value)}) end
            settings.disableChat = value
            -- Anti-filtering system must be disabled if no messages are being sent
            if value then
                originalDoNotRepeatState = not settings.repeatTagged
                doNotRepeatTaggedToggle:Set(true)
                originalFullModeState = settings.boothGameFullMode
                fullModeToggle:Set(true)
            else
                doNotRepeatTaggedToggle:Set(originalDoNotRepeatState)
                fullModeToggle:Set(originalFullModeState)
            end
        end
    })
    fullModeToggle = settingsTab:CreateToggle({
        Name = "List answer options on sign and booth",
        CurrentValue = settings.boothGameFullMode,
        Callback = function(value)
            if Telemetry then Telemetry:Action("ui.interaction", {control = "List answer options on sign and booth", value = tostring(value)}) end
            if not value and settings.disableChat then
                notify("Can't change setting", 'This setting cannot be changed while the "do not send quiz messages in the chat" setting is enabled')
                fullModeToggle:Set(true)
                return
            end
            settings.boothGameFullMode = value
        end
    })
    settingsTab:CreateToggle({
        Name = "Use roman numbers for sign timer to bypass filtering",
        CurrentValue = settings.romanNumbers,
        Callback = function(value)
            if Telemetry then Telemetry:Action("ui.interaction", {control = "Use roman numbers for sign timer to bypass filtering", value = tostring(value)}) end
            settings.romanNumbers = value
        end
    })
    settingsTab:CreateToggle({
        Name = "Disable push notifications while a quiz is in progress",
        CurrentValue = settings.boothGameSuppressNotifs,
        Callback = function(value)
            if Telemetry then Telemetry:Action("ui.interaction", {control = "Disable push notifications while a quiz is in progress", value = tostring(value)}) end
            if not value then
                SuppressBoothGameNotifications(false)
            end
            settings.boothGameSuppressNotifs = value
        end
    })
end

settingsTab:CreateSection("Miscellaneous settings")
doNotRepeatTaggedToggle = settingsTab:CreateToggle({
    Name = "Do not repeat tagged messages",
    CurrentValue = not settings.repeatTagged,
    Callback = function(value)
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Do not repeat tagged messages", value = tostring(value)}) end
        if not value and settings.disableChat then
            notify("Can't change setting", 'This setting cannot be changed while the "do not send quiz messages in the chat" setting is enabled')
            doNotRepeatTaggedToggle:Set(true)
            return
        end
        settings.repeatTagged = not value
        messageFiltered = false
    end
})
settingsTab:CreateToggle({
    Name = "Send detailed category list in chat (may get tagged)",
    CurrentValue = settings.sendDetailedCategorylist,
    Callback = function(value)
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Send detailed category list in chat (may get tagged)", value = tostring(value)}) end
        settings.sendDetailedCategorylist = value
    end
})

if outdated then
    settingsTab:CreateToggle({
        Name = "Disable outdated version alerts",
        CurrentValue = getDataFileValue("disableVersionAlert"),
        Callback = function(value)
            if Telemetry then Telemetry:Action("ui.interaction", {control = "Disable outdated version alerts", value = tostring(value)}) end
            writeToDataFile("disableVersionAlert", value)
        end
    })
end

settingsTab:CreateSection("Disable script")
settingsTab:CreateButton({
    Name = "Destory UI and disable script",
    Callback = function()
        if Telemetry then Telemetry:Action("ui.interaction", {control = "Destory UI and disable script"}) end
        chatConnection:Disconnect()
        quizCooldown = true
        quizRunning = false
        currentQuestion = nil
        questionAnsweredBy = nil
        awaitingAnswer = false
        ContextActionService:UnbindAction("ToggleUI")
        if Telemetry then Telemetry:Log("script.session_end", {reason = "user_unloaded"}, "ended") end
        library:Destroy()
        setgenv("QUIZBOT_RUNNING", false)
    end
})

return CustomCategoryManager