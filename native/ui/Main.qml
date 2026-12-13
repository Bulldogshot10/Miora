import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: root

    visible: true
    width: 420
    height: 860
    minimumWidth: 340
    minimumHeight: 640
    title: "Miora"
    color: canvas

    font.family: "Roboto"
    readonly property bool darkMode: miora.darkMode

    Material.theme: root.darkMode ? Material.Dark : Material.Light
    Material.primary: plum
    Material.accent: rose
    Material.background: canvas
    Material.foreground: ink

    // Semantic palette: every screen reads from these tokens.
    readonly property color canvas: darkMode ? "#141116" : "#F7F3F0"
    readonly property color surface: darkMode ? "#201B23" : "#FFFFFF"
    readonly property color surfaceSoft: darkMode ? "#2B242F" : "#F1E9ED"
    readonly property color ink: darkMode ? "#F4EEF2" : "#2B2229"
    readonly property color muted: darkMode ? "#B8AAB6" : "#71656E"
    readonly property color mutedSoft: darkMode ? "#918592" : "#756A73"
    readonly property color rose: darkMode ? "#D58EAA" : "#A45D78"
    readonly property color roseDeep: darkMode ? "#F0B5CB" : "#82445E"
    readonly property color rosePale: darkMode ? "#3B2934" : "#F3E5EB"
    readonly property color plum: darkMode ? "#2A202B" : "#382A36"
    readonly property color plumSoft: darkMode ? "#392C3A" : "#4B3948"
    readonly property color sage: darkMode ? "#A4CBAA" : "#506D59"
    readonly property color sagePale: darkMode ? "#26372C" : "#E8F0E9"
    readonly property color line: darkMode ? "#3B323D" : "#E9DFE4"
    readonly property color warning: darkMode ? "#E6A08F" : "#9D5548"

    property int currentTab: 0
    property string calendarMonth: miora.todayIsoDate().slice(0, 7)
    property string calendarSelectedDate: miora.todayIsoDate()
    property string periodStartDate: miora.todayIsoDate()
    property string periodEndDate: ""
    property string checkinDate: miora.todayIsoDate()
    property real moodScore: 3
    property real energyScore: 3
    property var selectedSymptoms: []
    property var symptomSeverities: ({})
    property bool checkinDirty: false
    property bool checkinHasExisting: false
    property bool checkinLoadError: false
    property string checkinMessage: ""
    property string committedCheckinDate: miora.todayIsoDate()
    property string pendingCheckinDate: ""
    property int pendingNavigation: -1
    property string exportPassphrase: ""
    property string exportPassphraseAgain: ""
    property string encryptedBackupText: ""
    property string importPayload: ""
    property string importPassphrase: ""
    property string backupError: ""
    property string backupStatus: ""
    property bool confirmingBleedingEnd: false
    property string lastBleedingDate: ""
    property string moodValueLabel: ""
    readonly property var moodLabels: ["", "Low", "Uneasy", "Okay", "Good", "Great"]

    function twoDigits(value) {
        return value < 10 ? "0" + value : String(value)
    }

    function changeCalendarMonth(offset) {
        const parts = root.calendarMonth.split("-")
        const monthDate = new Date(Number(parts[0]), Number(parts[1]) - 1 + offset, 1)
        root.calendarMonth = monthDate.getFullYear() + "-"
            + twoDigits(monthDate.getMonth() + 1)
    }

    function calendarMonthTitle() {
        const parts = root.calendarMonth.split("-")
        return Qt.formatDate(
            new Date(Number(parts[0]), Number(parts[1]) - 1, 1),
            "MMMM yyyy")
    }

    function calendarDateLabel(isoDate) {
        const parts = isoDate.split("-")
        if (parts.length !== 3)
            return isoDate
        return Qt.formatDate(
            new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2])),
            "dddd, d MMMM yyyy")
    }

    function containsDate(dates, isoDate) {
        if (!dates)
            return false
        for (let index = 0; index < dates.length; ++index) {
            if (dates[index] === isoDate)
                return true
        }
        return false
    }

    function recentDates(dates) {
        const result = []
        if (!dates)
            return result
        for (let index = dates.length - 1; index >= 0 && result.length < 3; --index)
            result.push(dates[index])
        return result
    }

    function reverseDates(dates) {
        const result = []
        if (!dates)
            return result
        for (let index = dates.length - 1; index >= 0; --index)
            result.push(dates[index])
        return result
    }

    function calendarDays() {
        const parts = root.calendarMonth.split("-")
        const year = Number(parts[0])
        const month = Number(parts[1])
        const firstDay = new Date(year, month - 1, 1)
        const mondayOffset = (firstDay.getDay() + 6) % 7
        const periodStarts = miora.dashboard.periodStarts || []
        const checkinDates = miora.dashboard.checkinDates || []
        const today = miora.todayIsoDate()
        const days = []

        for (let slot = 0; slot < 42; ++slot) {
            const date = new Date(year, month - 1, slot - mondayOffset + 1)
            const isoDate = date.getFullYear() + "-"
                + twoDigits(date.getMonth() + 1) + "-"
                + twoDigits(date.getDate())
            days.push({
                isoDate: isoDate,
                dayNumber: date.getDate(),
                inMonth: date.getFullYear() === year && date.getMonth() === month - 1,
                isToday: isoDate === today,
                isSelected: isoDate === root.calendarSelectedDate,
                isPeriodStart: root.containsDate(periodStarts, isoDate),
                hasCheckin: root.containsDate(checkinDates, isoDate)
            })
        }
        return days
    }

    function selectedDateSummary() {
        const events = []
        if (root.selectedHasPeriodStart)
            events.push("Period first day")
        if (root.selectedHasCheckin)
            events.push("Daily check-in")
        return events.length ? events.join(" · ") : "No saved records for this day"
    }

    readonly property bool selectedHasPeriodStart:
        root.containsDate(miora.dashboard.periodStarts, calendarSelectedDate)
    readonly property bool selectedHasCheckin:
        root.containsDate(miora.dashboard.checkinDates, calendarSelectedDate)

    function toggleSymptom(code, checked) {
        const next = selectedSymptoms.slice()
        const severities = Object.assign({}, symptomSeverities)
        const index = next.indexOf(code)
        if (checked && index < 0) {
            next.push(code)
            severities[code] = 1
        } else if (!checked && index >= 0) {
            next.splice(index, 1)
            delete severities[code]
        }
        selectedSymptoms = next
        symptomSeverities = severities
        checkinDirty = true
    }

    function setSymptomSeverity(code, severity) {
        const next = Object.assign({}, symptomSeverities)
        next[code] = severity
        symptomSeverities = next
        checkinDirty = true
    }

    function symptomEntries() {
        return selectedSymptoms.map(function(code) {
            return { code: code, severity: symptomSeverities[code] || 1 }
        })
    }

    function loadCheckin(forceDiscard) {
        if (checkinDirty && forceDiscard !== true) {
            pendingCheckinDate = checkinDate
            discardChangesDialog.open()
            return
        }
        const record = miora.loadDailyCheckin(checkinDate)
        if (!record.ok) {
            checkinLoadError = true
            checkinMessage = record.error || "Couldn't load this date. Try again."
            checkinDirty = false
            return
        }
        checkinLoadError = false
        checkinHasExisting = record.found
        moodScore = record.found ? record.moodScore : 3
        energyScore = record.found ? record.energyScore : 3
        selectedSymptoms = record.found
            ? record.symptoms.map(function(item) { return item.code })
            : []
        const severities = {}
        if (record.found) {
            record.symptoms.forEach(function(item) {
                severities[item.code] = item.severity
            })
        }
        symptomSeverities = severities
        checkinDirty = false
        committedCheckinDate = checkinDate
        checkinMessage = record.found
            ? "Saved check-in loaded. Saving again will update this date."
            : "No check-in saved for this date yet."
    }

    function navigateTo(index) {
        if (currentTab === 2 && index !== 2 && checkinDirty) {
            pendingNavigation = index
            pendingCheckinDate = ""
            discardChangesDialog.open()
            return
        }
        currentTab = index
        if (index === 2)
            loadCheckin()
    }

    function saveCheckin() {
        if (checkinLoadError || !checkinDate)
            return
        const saved = miora.saveDailyCheckin(
            checkinDate,
            Math.round(moodScore),
            Math.round(energyScore),
            symptomEntries())
        if (saved) {
            checkinDirty = false
            checkinHasExisting = true
            checkinMessage = "Check-in saved for " + checkinDate + "."
        } else {
            checkinMessage = miora.statusMessage
        }
    }

    function savePeriod() {
        if (!root.periodStartDate || root.periodStartDate.length !== 10)
            return
        if (root.periodEndDate
            && (root.periodEndDate < root.periodStartDate
                || root.periodEndDate > miora.todayIsoDate()))
            return
        miora.logPeriodStart(root.periodStartDate, root.periodEndDate)
    }

    function submitBleedingStatus(stillBleeding, endDate) {
        if (!miora.dashboard.hasBleedingPrompt)
            return
        const saved = miora.reportBleedingStatus(
            miora.dashboard.bleedingPromptPeriodStart,
            stillBleeding,
            endDate || "")
        if (saved) {
            confirmingBleedingEnd = false
            lastBleedingDate = ""
        }
    }

    function createBackup() {
        backupError = ""
        backupStatus = ""
        encryptedBackupText = ""
        if (exportPassphrase.length < 12) {
            backupError = "Use a backup passphrase with at least 12 characters."
            return
        }
        if (exportPassphrase !== exportPassphraseAgain) {
            backupError = "The backup passphrases do not match."
            return
        }
        const result = miora.createEncryptedBackup(exportPassphrase)
        if (!result.ok) {
            backupError = result.error || "Could not create the encrypted backup."
            return
        }
        encryptedBackupText = result.encryptedText
        backupStatus = "Encrypted backup created. Store this text separately from your device."
        exportPassphrase = ""
        exportPassphraseAgain = ""
    }

    function restoreBackup() {
        backupError = ""
        backupStatus = ""
        if (!importPayload.trim()) {
            backupError = "Paste the encrypted Miora backup first."
            return
        }
        if (!importPassphrase) {
            backupError = "Enter the backup passphrase."
            return
        }
        restoreConfirmationDialog.open()
    }

    function performBackupRestore() {
        const result = miora.restoreEncryptedBackup(importPayload, importPassphrase)
        if (!result.ok) {
            backupError = result.error || "Could not restore this backup."
            return
        }
        backupStatus = "Backup restored. Current local history has been replaced."
        importPayload = ""
        importPassphrase = ""
        encryptedBackupText = ""
    }

    function guidanceFor(code) {
        return symptomGuidance[code] || null
    }

    readonly property var symptomGuidance: ({
        cramps: {
            title: "Period cramps",
            summary: "Period pain is commonly caused by the uterus contracting during menstruation.",
            actions: [
                "Place a heat pad or hot-water bottle wrapped in a towel on the lower abdomen, or try a warm bath or shower.",
                "Try gentle movement such as walking, swimming or yoga if it feels comfortable.",
                "Ibuprofen and other anti-inflammatory pain relievers can help period pain. Follow the product label and ask a pharmacist or clinician whether an anti-inflammatory is suitable for your health history and other medicines."
            ],
            seekCare: "Get medical advice if pain is severe or worse than usual, painkillers do not help, periods become heavier or irregular, or pain affects sex, urination or bowel movements.",
            sources: [
                { label: "NHS · Period pain", url: "https://www.nhs.uk/symptoms/period-pain/" },
                { label: "NHS · Period problems", url: "https://www.nhs.uk/conditions/periods/period-problems/" }
            ]
        },
        bloating: {
            title: "Bloating",
            summary: "Bloating can occur around a period. Digestive gas, constipation and food triggers can also contribute.",
            actions: [
                "Drink water and keep up gentle regular movement; a walk can help when you feel bloated.",
                "Try smaller, more frequent meals rather than large meals.",
                "Notice whether fizzy drinks, excess caffeine or particular foods make it worse, and reduce personal triggers.",
                "If constipation is present, fibre-containing foods such as oats may help. A pharmacist can explain whether an option such as simeticone is appropriate for trapped wind."
            ],
            seekCare: "Arrange a medical review if bloating is frequent, persistent, associated with unintentional weight loss or blood in stool, or does not improve after changes.",
            sources: [
                { label: "NHS · Bloating", url: "https://www.nhs.uk/symptoms/bloating/" },
                { label: "NHS · PMS", url: "https://www.nhs.uk/conditions/pre-menstrual-syndrome/" }
            ]
        },
        headache: {
            title: "Headache",
            summary: "Hormone changes around menstruation can be associated with headaches or menstrual migraine. A symptom diary can help reveal timing and triggers.",
            actions: [
                "Drink water, eat regular meals and avoid skipping meals.",
                "Rest, relax and take breaks from prolonged screen use if it aggravates the headache.",
                "If you have migraine-like symptoms, resting in a dark, quiet room may help.",
                "Paracetamol or ibuprofen can help some headaches. Follow the product label and ask a pharmacist if you are unsure which medicine is suitable.",
                "Record when the headache starts, how long it lasts and whether it occurs near the period; bring the pattern to a clinician if it recurs."
            ],
            seekCare: "Seek urgent help for a sudden, extremely painful headache, weakness or numbness, trouble speaking or walking, confusion, seizure or loss of vision. Speak with a clinician about headaches that recur, worsen or are difficult to control.",
            sources: [
                { label: "NHS · Headaches", url: "https://www.nhs.uk/symptoms/headaches/" },
                { label: "NHS · Migraine", url: "https://www.nhs.uk/conditions/migraine/" }
            ]
        },
        fatigue: {
            title: "Fatigue",
            summary: "Tiredness and sleep changes are recognised premenstrual symptoms, but fatigue can also have causes unrelated to the menstrual cycle.",
            actions: [
                "Keep a regular sleep and wake schedule, including on weekends.",
                "Use gentle, regular aerobic activity such as walking, cycling or swimming; scale it to how you feel.",
                "Eat regular, balanced meals. If large meals feel uncomfortable, smaller meals more often may be easier.",
                "Track fatigue alongside period dates, sleep and bleeding so a clinician can see whether a pattern repeats."
            ],
            seekCare: "Speak with a healthcare professional if fatigue is persistent, unusually intense, affects normal activities or occurs with very heavy bleeding. Do not automatically attribute ongoing fatigue to PMS.",
            sources: [
                { label: "ACOG · Premenstrual Syndrome", url: "https://www.acog.org/womens-health/faqs/premenstrual-syndrome" },
                { label: "NHS · PMS", url: "https://www.nhs.uk/conditions/pre-menstrual-syndrome/" }
            ]
        },
        mood_changes: {
            title: "Mood changes",
            summary: "Irritability, anxiety, low mood and mood swings can occur before a period. Repeated daily tracking helps show whether symptoms follow a cycle-related pattern.",
            actions: [
                "Protect a consistent sleep routine and include regular physical activity where possible.",
                "Try a stress-management practice you find comfortable, such as breathing exercises, yoga or meditation.",
                "Record mood and symptom severity every day across at least two or three months, along with period dates.",
                "Cognitive behavioural therapy (CBT) is an evidence-supported treatment option for PMS. A clinician can discuss this and other treatments if symptoms are disruptive."
            ],
            seekCare: "Talk with a clinician if mood symptoms repeatedly interfere with daily life or relationships. If you feel at risk of harming yourself or cannot stay safe, seek urgent local mental-health or emergency support.",
            sources: [
                { label: "RCOG · Managing PMS", url: "https://www.rcog.org.uk/for-the-public/browse-our-patient-information/managing-premenstrual-syndrome-pms/" },
                { label: "ACOG · Premenstrual Syndrome", url: "https://www.acog.org/womens-health/faqs/premenstrual-syndrome" },
                { label: "NHS · PMS", url: "https://www.nhs.uk/conditions/pre-menstrual-syndrome/" }
            ]
        }
    })

    Dialog {
        id: discardChangesDialog
        modal: true
        title: "Discard unsaved check-in?"
        standardButtons: Dialog.Discard | Dialog.Cancel
        onAccepted: {
            root.checkinDirty = false
            if (root.pendingCheckinDate.length > 0) {
                root.checkinDate = root.pendingCheckinDate
                root.pendingCheckinDate = ""
                root.loadCheckin(true)
            }
            if (root.pendingNavigation >= 0) {
                root.currentTab = root.pendingNavigation
                root.pendingNavigation = -1
                if (root.currentTab === 2)
                    root.loadCheckin(true)
            }
        }
        onRejected: {
            if (root.pendingCheckinDate.length > 0) {
                root.checkinDate = root.committedCheckinDate
                root.pendingCheckinDate = ""
            }
            root.pendingNavigation = -1
        }
        contentItem: Label {
            text: "Your changes have not been saved. Discard them and continue?"
            color: root.ink
            wrapMode: Text.WordWrap
        }
    }

    Dialog {
        id: restoreConfirmationDialog
        modal: true
        title: "Replace local history?"
        standardButtons: Dialog.Yes | Dialog.No
        onAccepted: root.performBackupRestore()
        contentItem: Label {
            text: "Restoring this backup replaces every period and daily check-in currently stored on this device."
            color: root.ink
            wrapMode: Text.WordWrap
        }
    }

    component PageHeading: ColumnLayout {
        required property string eyebrow
        required property string titleText
        required property string supportingText

        Layout.fillWidth: true
        Layout.leftMargin: 20
        Layout.rightMargin: 20
        spacing: 5

        Label {
            text: parent.eyebrow
            color: root.roseDeep
            font.pixelSize: 10
            font.weight: Font.DemiBold
            font.letterSpacing: 1.5
        }
        Label {
            Layout.fillWidth: true
            text: parent.titleText
            color: root.ink
            font.pixelSize: 27
            font.weight: Font.DemiBold
            wrapMode: Text.WordWrap
        }
        Label {
            Layout.fillWidth: true
            text: parent.supportingText
            color: root.muted
            font.pixelSize: 13
            lineHeight: 1.25
            wrapMode: Text.WordWrap
        }
    }

    component SectionLabel: Label {
        color: root.roseDeep
        font.pixelSize: 10
        font.weight: Font.DemiBold
        font.letterSpacing: 1.35
    }

    component StatusNote: Rectangle {
        required property string message
        Layout.fillWidth: true
        Layout.leftMargin: 20
        Layout.rightMargin: 20
        visible: message.length > 0
        implicitHeight: noteText.implicitHeight + 22
        radius: 13
        color: root.sagePale

        Label {
            id: noteText
            anchors.fill: parent
            anchors.leftMargin: 13
            anchors.rightMargin: 13
            anchors.topMargin: 10
            anchors.bottomMargin: 10
            text: parent.message
            color: root.sage
            font.pixelSize: 12
            wrapMode: Text.WordWrap
            verticalAlignment: Text.AlignVCenter
        }
    }

    component StatTile: Rectangle {
        required property var value
        required property string label
        Layout.fillWidth: true
        implicitHeight: 94
        radius: 16
        color: root.surface
        border.color: root.line
        border.width: 1

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 4
            Label {
                Layout.fillWidth: true
                text: parent.parent.value
                color: root.ink
                font.pixelSize: 23
                font.weight: Font.DemiBold
                horizontalAlignment: Text.AlignHCenter
            }
            Label {
                Layout.fillWidth: true
                text: parent.parent.label
                color: root.muted
                font.pixelSize: 10
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }

    component InsightRow: RowLayout {
        required property string label
        required property var value
        Layout.fillWidth: true
        spacing: 12

        Label {
            Layout.fillWidth: true
            text: parent.label
            color: root.muted
            font.pixelSize: 13
            wrapMode: Text.WordWrap
        }
        Label {
            Layout.maximumWidth: 150
            text: parent.value
            color: root.ink
            font.pixelSize: 13
            font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignRight
            wrapMode: Text.WordWrap
        }
    }

    component Hairline: Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: root.line
    }

    background: Rectangle {
        color: root.canvas
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 68
            color: root.canvas

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                spacing: 12

                Rectangle {
                    Layout.preferredWidth: 38
                    Layout.preferredHeight: 38
                    radius: 12
                    color: root.rosePale
                    Label {
                        anchors.centerIn: parent
                        text: "m"
                        color: root.roseDeep
                        font.pixelSize: 25
                        font.weight: Font.DemiBold
                    }
                }

                ColumnLayout {
                    spacing: 1
                    Label {
                        text: "miora"
                        color: root.ink
                        font.pixelSize: 22
                        font.weight: Font.DemiBold
                    }
                    Label {
                        text: "CYCLE & WELLNESS JOURNAL"
                        visible: root.width >= 390
                        color: root.muted
                        font.pixelSize: 8
                        font.weight: Font.DemiBold
                        font.letterSpacing: 1.35
                    }
                }

                Item { Layout.fillWidth: true }

                Rectangle {
                    Layout.preferredWidth: 82
                    Layout.preferredHeight: 30
                    radius: 15
                    color: root.sagePale
                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 6
                        Rectangle {
                            width: 6
                            height: 6
                            radius: 3
                            color: miora.ready ? root.sage : root.warning
                        }
                        Label {
                            text: miora.ready ? "ON DEVICE" : "OFFLINE"
                            color: miora.ready ? root.sage : root.warning
                            font.pixelSize: 8
                            font.weight: Font.DemiBold
                            font.letterSpacing: 0.5
                        }
                    }
                }

                ToolButton {
                    Layout.preferredWidth: 48
                    Layout.preferredHeight: 48
                    text: root.darkMode ? "☀" : "☾"
                    font.pixelSize: 19
                    onClicked: miora.darkMode = !miora.darkMode
                    Accessible.name: root.darkMode
                        ? "Switch to light theme" : "Switch to dark theme"
                }
            }
        }

        StackLayout {
            id: pageStack
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: root.currentTab

            ScrollView {
                id: homePage
                clip: true
                contentWidth: availableWidth
                ScrollBar.vertical.policy: ScrollBar.AsNeeded

                ColumnLayout {
                    width: homePage.availableWidth
                    spacing: 18

                    Item { Layout.preferredHeight: 2 }

                    PageHeading {
                        eyebrow: "YOUR CYCLE"
                        titleText: miora.dashboard.hasPeriod
                            ? "Cycle day " + miora.dashboard.cycleDay
                            : "Your cycle, at a glance"
                        supportingText: miora.dashboard.hasPeriod
                            ? "A personal view of where you are in your cycle."
                            : "Log your last period to begin learning your individual pattern."
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        implicitHeight: phaseContent.implicitHeight + 40
                        radius: 18
                        color: root.plum

                        ColumnLayout {
                            id: phaseContent
                            anchors.fill: parent
                            anchors.margins: 20
                            spacing: 11

                            RowLayout {
                                Layout.fillWidth: true
                                SectionLabel {
                                    text: "CURRENT PHASE"
                                    color: "#DDBAC8"
                                }
                                Item { Layout.fillWidth: true }
                                Label {
                                    visible: miora.dashboard.isPersonalizedPhase === true
                                    text: "PERSONALIZED"
                                    color: "#F4DCE6"
                                    font.pixelSize: 8
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 0.8
                                }
                            }

                            Label {
                                Layout.fillWidth: true
                                text: miora.dashboard.phaseLabel || "Still learning your cycle"
                                color: "#FFF8FA"
                                font.pixelSize: 23
                                font.weight: Font.DemiBold
                                wrapMode: Text.WordWrap
                            }

                            Label {
                                Layout.fillWidth: true
                                text: miora.dashboard.phaseDescription
                                    || "Add a period date and Miora can begin building a picture of your rhythm."
                                color: "#D7C9D2"
                                font.pixelSize: 13
                                lineHeight: 1.25
                                wrapMode: Text.WordWrap
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 5
                                columnSpacing: 4
                                rowSpacing: 4
                                Repeater {
                                    model: [
                                        { label: "Menstrual", key: "menstrual" },
                                        { label: "Follicular", key: "follicular" },
                                        { label: "Ovulation", key: "ovulationWindow" },
                                        { label: "Luteal", key: "luteal" },
                                        { label: "Uncertain", key: "uncertain" }
                                    ]
                                    delegate: ColumnLayout {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        spacing: 3
                                        Label {
                                            Layout.fillWidth: true
                                            text: Math.round((miora.dashboard.phaseProbabilities || {})[modelData.key] * 100) + "%"
                                            color: "#FFF8FA"
                                            font.pixelSize: 14
                                            font.weight: Font.DemiBold
                                            horizontalAlignment: Text.AlignHCenter
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            text: modelData.label
                                            color: "#D7C9D2"
                                            font.pixelSize: 8
                                            wrapMode: Text.WordWrap
                                            horizontalAlignment: Text.AlignHCenter
                                        }
                                    }
                                }
                            }

                            Label {
                                Layout.fillWidth: true
                                text: (miora.dashboard.isPersonalizedPhase ? "Personalized model" : "Initial Bayesian priors")
                                    + (miora.dashboard.cycleHistoryAvailable
                                        ? " · " + miora.dashboard.completedIntervalsUsed + " cycle intervals"
                                        : " · Population cycle prior")
                                    + (miora.dashboard.bleedingHistoryAvailable
                                        ? " · " + miora.dashboard.completedBleedingDurationsUsed + " confirmed bleeding durations"
                                        : " · Population bleeding prior")
                                    + " · Most likely: " + Math.round(miora.dashboard.phaseConfidence * 100) + "%"
                                color: "#D7C9D2"
                                font.pixelSize: 10
                                wrapMode: Text.WordWrap
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        implicitHeight: forecastContent.implicitHeight + 34
                        radius: 17
                        color: root.surface
                        border.color: root.line
                        border.width: 1

                        ColumnLayout {
                            id: forecastContent
                            anchors.fill: parent
                            anchors.margins: 18
                            spacing: 7

                            SectionLabel { text: "NEXT PERIOD WINDOW" }

                            Label {
                                Layout.fillWidth: true
                                text: miora.dashboard.hasPrediction
                                    ? miora.dashboard.expectedNextPeriodStart
                                    : "Not enough history yet"
                                color: root.ink
                                font.pixelSize: 21
                                font.weight: Font.DemiBold
                                wrapMode: Text.WordWrap
                            }

                            Label {
                                Layout.fillWidth: true
                                visible: miora.dashboard.hasPrediction === true
                                text: "Estimated window: "
                                    + miora.dashboard.earliestNextPeriodStart
                                    + " to " + miora.dashboard.latestNextPeriodStart
                                color: root.muted
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                            }

                            Label {
                                Layout.fillWidth: true
                                visible: miora.dashboard.hasPrediction !== true
                                text: "Log a few period starts to build your personal forecast."
                                color: root.muted
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        visible: miora.dashboard.hasBleedingPrompt === true
                        implicitHeight: bleedingPromptContent.implicitHeight + 34
                        radius: 17
                        color: root.surface
                        border.color: root.line
                        border.width: 1

                        ColumnLayout {
                            id: bleedingPromptContent
                            anchors.fill: parent
                            anchors.margins: 17
                            spacing: 10

                            SectionLabel {
                                text: miora.dashboard.completedBleedingDurationsUsed > 0
                                    ? "BLEEDING CHECK · PERSONAL ESTIMATE"
                                    : "BLEEDING CHECK · FIRST-CYCLE BASELINE"
                            }
                            Label {
                                Layout.fillWidth: true
                                text: "Are you still bleeding today?"
                                color: root.ink
                                font.pixelSize: 17
                                font.weight: Font.DemiBold
                                wrapMode: Text.WordWrap
                            }
                            Label {
                                Layout.fillWidth: true
                                text: "Your current model expects bleeding to last around "
                                    + miora.dashboard.predictedBleedingDuration + " days. Your answer updates your personal bleeding-duration model."
                                color: root.muted
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                visible: !root.confirmingBleedingEnd
                                spacing: 8
                                Button {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 48
                                    text: "Yes, still bleeding"
                                    onClicked: root.submitBleedingStatus(true, "")
                                    contentItem: Label {
                                        text: parent.parent.text
                                        color: root.roseDeep
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        radius: 12
                                        color: root.rosePale
                                    }
                                }
                                Button {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 48
                                    text: "No, it stopped"
                                    onClicked: root.confirmingBleedingEnd = true
                                    contentItem: Label {
                                        text: parent.parent.text
                                        color: "#FFFFFF"
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        radius: 12
                                        color: root.rose
                                    }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                visible: root.confirmingBleedingEnd
                                spacing: 8
                                Label {
                                    text: "What was your last day of bleeding? (YYYY-MM-DD)"
                                    color: root.muted
                                    font.pixelSize: 12
                                }
                                TextField {
                                    id: lastBleedingDateField
                                    Layout.fillWidth: true
                                    implicitHeight: 48
                                    text: root.lastBleedingDate
                                    placeholderText: "Last day of bleeding"
                                    color: root.ink
                                    onTextChanged: root.lastBleedingDate = text
                                    background: Rectangle {
                                        radius: 12
                                        color: root.canvas
                                        border.color: root.line
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    Button {
                                        Layout.fillWidth: true
                                        text: "Back"
                                        onClicked: {
                                            root.confirmingBleedingEnd = false
                                            root.lastBleedingDate = ""
                                        }
                                    }
                                    Button {
                                        Layout.fillWidth: true
                                        text: "Confirm last day"
                                        enabled: root.lastBleedingDate.length === 10
                                        onClicked: root.submitBleedingStatus(false, root.lastBleedingDate)
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        spacing: 8

                        Button {
                            id: homeCheckinAction
                            Layout.fillWidth: true
                            Layout.preferredHeight: 104
                            onClicked: root.navigateTo(2)
                            contentItem: ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 4
                                Label {
                                    text: "DAILY CHECK-IN"
                                    color: root.roseDeep
                                    font.pixelSize: 9
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 0.7
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: "How are you feeling today?"
                                    color: root.ink
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    wrapMode: Text.WordWrap
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: "Mood, energy and symptoms"
                                    color: root.muted
                                    font.pixelSize: 10
                                    wrapMode: Text.WordWrap
                                }
                            }
                            background: Rectangle {
                                radius: 15
                                color: root.surface
                                border.color: root.line
                            }
                        }

                        Button {
                            id: homeCalendarAction
                            Layout.fillWidth: true
                            Layout.preferredHeight: 104
                            onClicked: root.navigateTo(1)
                            contentItem: ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 4
                                Label {
                                    text: "PERIOD HISTORY"
                                    color: root.roseDeep
                                    font.pixelSize: 9
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 0.7
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: (miora.dashboard.periodStarts || []).length
                                        + ((miora.dashboard.periodStarts || []).length === 1
                                            ? " start logged" : " starts logged")
                                    color: root.ink
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    wrapMode: Text.WordWrap
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: "View dates and cycle history"
                                    color: root.muted
                                    font.pixelSize: 10
                                    wrapMode: Text.WordWrap
                                }
                            }
                            background: Rectangle {
                                radius: 15
                                color: root.surface
                                border.color: root.line
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        spacing: 10

                        SectionLabel { text: "YOUR TRACKING" }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            StatTile {
                                value: miora.dashboard.cyclesTracked || 0
                                label: "cycles logged"
                            }
                            StatTile {
                                value: miora.dashboard.checkinsTracked || 0
                                label: "daily check-ins"
                            }
                            StatTile {
                                value: miora.dashboard.hasAverageCycleLength
                                    ? Math.round(miora.dashboard.averageCycleLength) + "d"
                                    : "—"
                                label: "average cycle"
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        implicitHeight: periodForm.implicitHeight + 36
                        radius: 17
                        color: root.surface
                        border.color: root.line
                        border.width: 1

                        ColumnLayout {
                            id: periodForm
                            anchors.fill: parent
                            anchors.margins: 18
                            spacing: 11

                            SectionLabel { text: "LOG A PERIOD" }

                            Label {
                                Layout.fillWidth: true
                                text: "Add the first day and, when bleeding has finished, its last day. These dates improve phase estimates."
                                color: root.muted
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                            }

                            TextField {
                                id: periodStartField
                                Layout.fillWidth: true
                                implicitHeight: 52
                                text: root.periodStartDate
                                placeholderText: "Start date · YYYY-MM-DD"
                                color: root.ink
                                placeholderTextColor: root.mutedSoft
                                font.pixelSize: 14
                                leftPadding: 14
                                rightPadding: 14
                                onTextChanged: root.periodStartDate = text
                                background: Rectangle {
                                    radius: 12
                                    color: root.canvas
                                    border.color: periodStartField.activeFocus
                                        ? root.rose : root.line
                                    border.width: periodStartField.activeFocus ? 2 : 1
                                }
                            }

                            TextField {
                                id: periodEndField
                                Layout.fillWidth: true
                                implicitHeight: 52
                                text: root.periodEndDate
                                placeholderText: "Last bleeding day · optional"
                                color: root.ink
                                placeholderTextColor: root.mutedSoft
                                font.pixelSize: 14
                                leftPadding: 14
                                rightPadding: 14
                                onTextChanged: root.periodEndDate = text
                                background: Rectangle {
                                    radius: 12
                                    color: root.canvas
                                    border.color: periodEndField.activeFocus
                                        ? root.rose : root.line
                                    border.width: periodEndField.activeFocus ? 2 : 1
                                }
                            }

                            Button {
                                id: savePeriodButton
                                Layout.fillWidth: true
                                implicitHeight: 50
                                text: "Save period"
                                enabled: root.periodStartDate.length === 10
                                    && root.periodStartDate <= miora.todayIsoDate()
                                    && (!root.periodEndDate
                                        || (root.periodEndDate >= root.periodStartDate
                                            && root.periodEndDate <= miora.todayIsoDate()))
                                onClicked: root.savePeriod()
                                contentItem: Label {
                                    text: savePeriodButton.text
                                    color: "#FFFFFF"
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: Rectangle {
                                    radius: 14
                                    color: savePeriodButton.down
                                        ? root.roseDeep : root.rose
                                }
                            }
                        }
                    }

                    StatusNote {
                        message: miora.statusMessage
                    }

                    Item { Layout.preferredHeight: 22 }
                }
            }

            ScrollView {
                id: calendarPage
                clip: true
                contentWidth: availableWidth
                ScrollBar.vertical.policy: ScrollBar.AsNeeded

                ColumnLayout {
                    width: calendarPage.availableWidth
                    spacing: 16

                    Item { Layout.preferredHeight: 2 }

                    PageHeading {
                        eyebrow: "CYCLE CALENDAR"
                        titleText: "Your cycle, in context"
                        supportingText: "See period starts and daily check-ins together. Tap a date to view its records."
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: root.width <= 350 ? 0 : (root.width < 400 ? 4 : 12)
                        Layout.rightMargin: root.width <= 350 ? 0 : (root.width < 400 ? 4 : 12)
                        implicitHeight: monthContent.implicitHeight + 32
                        radius: 18
                        color: root.surface
                        border.color: root.line
                        border.width: 1

                        ColumnLayout {
                            id: monthContent
                            anchors.fill: parent
                            anchors.margins: root.width < 400 ? 0 : 12
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                ToolButton {
                                    Layout.preferredWidth: 48
                                    Layout.preferredHeight: 48
                                    text: "‹"
                                    font.pixelSize: 25
                                    onClicked: root.changeCalendarMonth(-1)
                                    Accessible.name: "Previous month"
                                }

                                Label {
                                    Layout.fillWidth: true
                                    text: root.calendarMonthTitle()
                                    color: root.ink
                                    font.pixelSize: 18
                                    font.weight: Font.DemiBold
                                    horizontalAlignment: Text.AlignHCenter
                                }

                                ToolButton {
                                    Layout.preferredWidth: 48
                                    Layout.preferredHeight: 48
                                    text: "›"
                                    font.pixelSize: 25
                                    onClicked: root.changeCalendarMonth(1)
                                    Accessible.name: "Next month"
                                }
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 7
                                columnSpacing: 2

                                Repeater {
                                    model: ["M", "T", "W", "T", "F", "S", "S"]
                                    delegate: Label {
                                        required property string modelData
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 24
                                        text: modelData
                                        color: root.muted
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                }
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 7
                                columnSpacing: 0
                                rowSpacing: 3

                                Repeater {
                                    model: root.calendarDays()

                                    delegate: Button {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 48
                                        Layout.preferredHeight: 48
                                        Layout.minimumHeight: 48
                                        padding: 1
                                        Accessible.name: root.calendarDateLabel(modelData.isoDate)
                                            + (modelData.isPeriodStart ? ", period first day" : "")
                                            + (modelData.hasCheckin ? ", check-in saved" : "")
                                        flat: true
                                        onClicked: root.calendarSelectedDate = modelData.isoDate

                                        background: Rectangle {
                                            radius: 11
                                            color: modelData.isPeriodStart
                                                ? root.rose
                                                : (modelData.isSelected
                                                    ? root.rosePale : "transparent")
                                            border.color: modelData.isToday
                                                ? root.roseDeep : "transparent"
                                            border.width: modelData.isToday ? 1.5 : 0
                                            opacity: modelData.inMonth ? 1.0 : 0.32
                                        }

                                        contentItem: Column {
                                            spacing: 2

                                            Label {
                                                width: parent.width
                                                text: modelData.dayNumber
                                                color: modelData.isPeriodStart
                                                    ? "#FFFFFF" : root.ink
                                                font.pixelSize: 13
                                                font.weight: modelData.isToday
                                                    || modelData.isPeriodStart
                                                    ? Font.DemiBold : Font.Medium
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }

                                            Row {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                spacing: 3

                                                Rectangle {
                                                    width: 5
                                                    height: 5
                                                    radius: 3
                                                    visible: modelData.isPeriodStart
                                                    color: modelData.isPeriodStart
                                                        ? "#FFFFFF" : "transparent"
                                                }

                                                Rectangle {
                                                    width: 5
                                                    height: 5
                                                    radius: 3
                                                    visible: modelData.hasCheckin
                                                    color: root.sage
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            Hairline {}

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 16

                                RowLayout {
                                    spacing: 6
                                    Rectangle {
                                        width: 9
                                        height: 9
                                        radius: 5
                                        color: root.rose
                                    }
                                    Label {
                                        text: "Period first day"
                                        color: root.muted
                                        font.pixelSize: 11
                                    }
                                }

                                RowLayout {
                                    spacing: 6
                                    Rectangle {
                                        width: 9
                                        height: 9
                                        radius: 5
                                        color: root.sage
                                    }
                                    Label {
                                        text: "Check-in"
                                        color: root.muted
                                        font.pixelSize: 11
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        implicitHeight: selectedDateContent.implicitHeight + 32
                        radius: 18
                        color: root.surface
                        border.color: root.line
                        border.width: 1

                        ColumnLayout {
                            id: selectedDateContent
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 9

                            SectionLabel { text: "SELECTED DAY" }

                            Label {
                                Layout.fillWidth: true
                                text: root.calendarDateLabel(root.calendarSelectedDate)
                                color: root.ink
                                font.pixelSize: 17
                                font.weight: Font.DemiBold
                                wrapMode: Text.WordWrap
                            }

                            Label {
                                Layout.fillWidth: true
                                text: root.selectedDateSummary()
                                color: root.muted
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Button {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 48
                                    visible: root.calendarSelectedDate <= miora.todayIsoDate()
                                    text: "Open check-in"
                                    onClicked: {
                                        root.checkinDate = root.calendarSelectedDate
                                        root.loadCheckin()
                                        root.currentTab = 2
                                    }
                                    contentItem: Label {
                                        text: parent.text
                                        color: "#FFFFFF"
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        radius: 12
                                        color: root.rose
                                    }
                                }

                                Button {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 48
                                    visible: root.calendarSelectedDate <= miora.todayIsoDate()
                                    text: "Use as first day"
                                    onClicked: {
                                        root.periodStartDate = root.calendarSelectedDate
                                        root.periodEndDate = ""
                                        root.currentTab = 0
                                    }
                                    contentItem: Label {
                                        text: parent.text
                                        color: root.roseDeep
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        radius: 12
                                        color: root.rosePale
                                        border.color: root.line
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        implicitHeight: calendarPeriodContent.implicitHeight + 32
                        radius: 17
                        color: root.surface
                        border.color: root.line
                        border.width: 1

                        ColumnLayout {
                            id: calendarPeriodContent
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 10

                            SectionLabel { text: "ADD TO YOUR HISTORY" }
                            Label {
                                text: "Log a period"
                                color: root.ink
                                font.pixelSize: 18
                                font.weight: Font.DemiBold
                            }
                            Label {
                                Layout.fillWidth: true
                                text: "Add the first day and, when it has finished, the last day of bleeding. This helps Miora estimate the menstrual phase more accurately."
                                color: root.muted
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                            }

                            Label {
                                text: "First day of bleeding"
                                color: root.muted
                                font.pixelSize: 11
                            }
                            TextField {
                                id: calendarPeriodStartField
                                Layout.fillWidth: true
                                implicitHeight: 48
                                text: root.periodStartDate
                                placeholderText: "YYYY-MM-DD"
                                color: root.ink
                                onTextChanged: root.periodStartDate = text
                                background: Rectangle {
                                    radius: 12
                                    color: root.canvas
                                    border.color: calendarPeriodStartField.activeFocus
                                        ? root.rose : root.line
                                }
                            }

                            Label {
                                text: "Last day of bleeding · Optional"
                                color: root.muted
                                font.pixelSize: 11
                            }
                            TextField {
                                id: calendarPeriodEndField
                                Layout.fillWidth: true
                                implicitHeight: 48
                                text: root.periodEndDate
                                placeholderText: "YYYY-MM-DD"
                                color: root.ink
                                onTextChanged: root.periodEndDate = text
                                background: Rectangle {
                                    radius: 12
                                    color: root.canvas
                                    border.color: calendarPeriodEndField.activeFocus
                                        ? root.rose : root.line
                                }
                            }

                            Button {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 48
                                enabled: root.periodStartDate.length === 10
                                    && root.periodStartDate <= miora.todayIsoDate()
                                    && (!root.periodEndDate
                                        || (root.periodEndDate >= root.periodStartDate
                                            && root.periodEndDate <= miora.todayIsoDate()))
                                text: "Save period dates"
                                onClicked: root.savePeriod()
                                contentItem: Label {
                                    text: parent.parent.text
                                    color: "#FFFFFF"
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: Rectangle {
                                    radius: 12
                                    color: root.rose
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        spacing: 8

                        StatTile {
                            value: (miora.dashboard.periodStarts || []).length
                            label: (miora.dashboard.periodStarts || []).length === 1
                                ? "period start" : "period starts"
                        }
                        StatTile {
                            value: (miora.dashboard.checkinDates || []).length
                            label: (miora.dashboard.checkinDates || []).length === 1
                                ? "daily check-in" : "daily check-ins"
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        implicitHeight: historyContent.implicitHeight + 32
                        radius: 18
                        color: root.surface
                        border.color: root.line
                        border.width: 1

                        ColumnLayout {
                            id: historyContent
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true
                                SectionLabel { text: "RECENT ACTIVITY" }
                                Item { Layout.fillWidth: true }
                                Label {
                                    text: String((miora.dashboard.periodStarts || []).length
                                        + (miora.dashboard.checkinDates || []).length)
                                    color: root.muted
                                    font.pixelSize: 11
                                }
                            }

                            Label {
                                Layout.fillWidth: true
                                visible: (miora.dashboard.periodStarts || []).length === 0
                                    && (miora.dashboard.checkinDates || []).length === 0
                                text: "Your first period start and check-ins will appear here."
                                color: root.muted
                                font.pixelSize: 13
                                wrapMode: Text.WordWrap
                            }

                            Repeater {
                                model: root.reverseDates(miora.dashboard.periodStarts)
                                delegate: RowLayout {
                                    required property string modelData
                                    Layout.fillWidth: true
                                    spacing: 10
                                    Rectangle {
                                        width: 8
                                        height: 8
                                        radius: 4
                                        color: root.rose
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        text: modelData
                                        color: root.ink
                                        font.pixelSize: 13
                                    }
                                    Label {
                                        text: "FIRST DAY"
                                        color: root.roseDeep
                                        font.pixelSize: 9
                                        font.weight: Font.DemiBold
                                    }
                                }
                            }

                            Repeater {
                                model: root.reverseDates(miora.dashboard.checkinDates)
                                delegate: RowLayout {
                                    required property string modelData
                                    Layout.fillWidth: true
                                    spacing: 10
                                    Rectangle {
                                        width: 8
                                        height: 8
                                        radius: 4
                                        color: root.sage
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        text: modelData
                                        color: root.ink
                                        font.pixelSize: 13
                                    }
                                    Label {
                                        text: "CHECK-IN"
                                        color: root.sage
                                        font.pixelSize: 9
                                        font.weight: Font.DemiBold
                                    }
                                }
                            }
                        }
                    }

                    StatusNote {
                        message: miora.statusMessage
                    }

                    Item { Layout.preferredHeight: 22 }
                }
            }

            ScrollView {
                id: checkinPage
                clip: true
                contentWidth: availableWidth
                ScrollBar.vertical.policy: ScrollBar.AsNeeded

                ColumnLayout {
                    width: checkinPage.availableWidth
                    spacing: 18

                    Item { Layout.preferredHeight: 2 }

                    PageHeading {
                        eyebrow: "DAILY CHECK-IN"
                        titleText: "How are you today?"
                        supportingText: "A small daily note helps you notice patterns over time. Your notes stay on this device."
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        implicitHeight: checkinForm.implicitHeight + 36
                        radius: 17
                        color: root.surface
                        border.color: root.line
                        border.width: 1

                        ColumnLayout {
                            id: checkinForm
                            anchors.fill: parent
                            anchors.margins: 18
                            spacing: 13

                            SectionLabel { text: "CHECK-IN DATE" }

                            Label {
                                Layout.fillWidth: true
                                text: root.checkinHasExisting ? "Saved entry · edits will update this date" : "Past dates can be added or updated."
                                color: root.muted
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                            }

                            TextField {
                                id: checkinDateField
                                Layout.fillWidth: true
                                implicitHeight: 52
                                text: root.checkinDate
                                placeholderText: "Date · YYYY-MM-DD"
                                color: root.ink
                                placeholderTextColor: root.mutedSoft
                                font.pixelSize: 14
                                leftPadding: 14
                                rightPadding: 14
                                onTextChanged: root.checkinDate = text
                                onEditingFinished: root.loadCheckin()
                                background: Rectangle {
                                    radius: 12
                                    color: root.canvas
                                    border.color: checkinDateField.activeFocus
                                        ? root.rose : root.line
                                    border.width: checkinDateField.activeFocus ? 2 : 1
                                }
                            }

                            Hairline {}

                            RowLayout {
                                Layout.fillWidth: true
                                Label {
                                    text: "Mood"
                                    color: root.ink
                                    font.pixelSize: 15
                                    font.weight: Font.DemiBold
                                }
                                Item { Layout.fillWidth: true }
                                Label {
                                    text: root.moodLabels[Math.round(root.moodScore)] + " · " + Math.round(root.moodScore) + " / 5"
                                    color: root.roseDeep
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: width < 360 ? 2 : 3
                                columnSpacing: 7
                                rowSpacing: 7

                                Repeater {
                                    model: [
                                        { score: 1, label: "Low" },
                                        { score: 2, label: "Uneasy" },
                                        { score: 3, label: "Okay" },
                                        { score: 4, label: "Good" },
                                        { score: 5, label: "Great" }
                                    ]
                                    delegate: Button {
                                        id: moodChoice
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 48
                                        checkable: false
                                        property bool selected:
                                            Math.round(root.moodScore) === modelData.score
                                        enabled: !root.checkinLoadError
                                            && root.checkinDate === root.committedCheckinDate
                                        text: modelData.label
                                        onClicked: {
                                            root.moodScore = modelData.score
                                            root.checkinDirty = true
                                        }
                                        contentItem: Label {
                                            text: parent.parent.text
                                            color: moodChoice.selected ? "#FFFFFF" : root.ink
                                            font.pixelSize: 12
                                            font.weight: moodChoice.selected
                                                ? Font.DemiBold : Font.Medium
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                        }
                                        background: Rectangle {
                                            radius: 12
                                            color: moodChoice.selected ? root.rose : root.canvas
                                            border.color: moodChoice.selected ? root.rose : root.line
                                            border.width: 1
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Label {
                                    text: "Low"
                                    color: root.muted
                                    font.pixelSize: 10
                                }
                                Item { Layout.fillWidth: true }
                                Label {
                                    text: "Good"
                                    color: root.muted
                                    font.pixelSize: 10
                                }
                            }

                            Hairline {}

                            RowLayout {
                                Layout.fillWidth: true
                                Label {
                                    text: "Energy"
                                    color: root.ink
                                    font.pixelSize: 15
                                    font.weight: Font.DemiBold
                                }
                                Item { Layout.fillWidth: true }
                                Label {
                                    text: Math.round(root.energyScore) + " / 5"
                                    color: root.roseDeep
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                            }

                            Slider {
                                id: energySlider
                                Layout.fillWidth: true
                                implicitHeight: 32
                                from: 1
                                to: 5
                                stepSize: 1
                                value: root.energyScore
                                enabled: !root.checkinLoadError
                                    && root.checkinDate === root.committedCheckinDate
                                onMoved: {
                                    root.energyScore = value
                                    root.checkinDirty = true
                                }
                                background: Rectangle {
                                    x: energySlider.leftPadding
                                    y: energySlider.topPadding + energySlider.availableHeight / 2 - height / 2
                                    width: energySlider.availableWidth
                                    height: 4
                                    radius: 2
                                    color: root.line
                                    Rectangle {
                                        width: energySlider.visualPosition * parent.width
                                        height: parent.height
                                        radius: 2
                                        color: root.sage
                                    }
                                }
                                handle: Rectangle {
                                    x: energySlider.leftPadding
                                        + energySlider.visualPosition
                                        * (energySlider.availableWidth - width)
                                    y: energySlider.topPadding
                                        + energySlider.availableHeight / 2 - height / 2
                                    width: 20
                                    height: 20
                                    radius: 10
                                    color: root.sage
                                    border.color: "#FFFFFF"
                                    border.width: 3
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Label {
                                    text: "Very low"
                                    color: root.muted
                                    font.pixelSize: 10
                                }
                                Item { Layout.fillWidth: true }
                                Label {
                                    text: "Very high"
                                    color: root.muted
                                    font.pixelSize: 10
                                }
                            }

                            Hairline {}

                            Label {
                                text: "Symptoms"
                                color: root.ink
                                font.pixelSize: 16
                                font.weight: Font.DemiBold
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: width < 360 ? 1 : 2
                                rowSpacing: 3
                                columnSpacing: 8

                                Repeater {
                                    model: [
                                        { code: "cramps", label: "Cramps" },
                                        { code: "bloating", label: "Bloating" },
                                        { code: "headache", label: "Headache" },
                                        { code: "fatigue", label: "Fatigue" },
                                        { code: "mood_changes", label: "Mood changes" }
                                    ]
                                    delegate: Button {
                                        id: symptomChoice
                                        required property var modelData
                                        property bool selected:
                                            root.selectedSymptoms.indexOf(modelData.code) >= 0
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 48
                                        checkable: false
                                        enabled: !root.checkinLoadError
                                            && root.checkinDate === root.committedCheckinDate
                                        onClicked: root.toggleSymptom(modelData.code, !selected)

                                        contentItem: RowLayout {
                                            spacing: 9
                                            Rectangle {
                                                Layout.preferredWidth: 21
                                                Layout.preferredHeight: 21
                                                radius: 6
                                                color: symptomChoice.selected ? root.rose : root.surface
                                                border.color: symptomChoice.selected ? root.rose : root.mutedSoft
                                                border.width: 1
                                                Label {
                                                    anchors.centerIn: parent
                                                    visible: symptomChoice.selected
                                                    text: "✓"
                                                    color: "#FFFFFF"
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                }
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: modelData.label
                                                color: root.ink
                                                font.pixelSize: 13
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            Label {
                                                text: symptomChoice.selected ? "Selected" : "Add"
                                                color: symptomChoice.selected ? root.roseDeep : root.muted
                                                font.pixelSize: 10
                                            }
                                        }
                                        background: Rectangle {
                                            radius: 11
                                            color: parent.selected ? root.rosePale : "transparent"
                                            border.color: parent.selected ? root.rose : root.line
                                            border.width: 1
                                        }
                                    }
                                }
                            }

                            Hairline {}

                            Label {
                                text: "Symptom intensity"
                                color: root.ink
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                visible: root.selectedSymptoms.length > 0
                                Repeater {
                                    model: root.selectedSymptoms
                                    delegate: RowLayout {
                                        required property string modelData
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label {
                                            Layout.fillWidth: true
                                            text: root.guidanceFor(modelData).title
                                            color: root.ink
                                            font.pixelSize: 12
                                            wrapMode: Text.WordWrap
                                        }
                                        ComboBox {
                                            Layout.preferredWidth: 132
                                            implicitHeight: 44
                                            enabled: !root.checkinLoadError
                                                && root.checkinDate === root.committedCheckinDate
                                            model: ["Mild", "Moderate", "Severe"]
                                            currentIndex: (root.symptomSeverities[modelData] || 1) - 1
                                            onActivated: root.setSymptomSeverity(modelData, currentIndex + 1)
                                        }
                                    }
                                }
                            }

                            Label {
                                visible: root.selectedSymptoms.length === 0
                                text: "Choose a symptom above to set its intensity."
                                color: root.muted
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                            }

                            Button {
                                id: saveCheckinButton
                                Layout.fillWidth: true
                                implicitHeight: 50
                                enabled: !root.checkinLoadError
                                    && root.checkinDate.length === 10
                                    && root.checkinDate === root.committedCheckinDate
                                text: root.checkinHasExisting ? "Update check-in" : "Save check-in"
                                onClicked: root.saveCheckin()
                                contentItem: Label {
                                    text: saveCheckinButton.text
                                    color: "#FFFFFF"
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: Rectangle {
                                    radius: 14
                                    color: saveCheckinButton.down
                                        ? root.roseDeep : root.rose
                                }
                            }

                            Button {
                                id: loadCheckinButton
                                Layout.fillWidth: true
                                implicitHeight: 46
                                text: "Load saved check-in"
                                onClicked: root.loadCheckin()
                                contentItem: Label {
                                    text: loadCheckinButton.text
                                    color: root.roseDeep
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: Rectangle {
                                    radius: 14
                                    color: root.rosePale
                                }
                            }

                            Button {
                                Layout.fillWidth: true
                                visible: root.checkinLoadError
                                text: "Retry loading this date"
                                onClicked: root.loadCheckin(true)
                            }                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        spacing: 10
                        visible: root.selectedSymptoms.length > 0

                        SectionLabel { text: "EVIDENCE-BASED SELF-CARE" }
                        Label {
                            Layout.fillWidth: true
                            text: "Guidance for the symptoms selected above."
                            color: root.muted
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                        }

                        Repeater {
                            model: root.selectedSymptoms
                            delegate: Rectangle {
                                id: symptomGuideCard
                                required property string modelData
                                property bool expanded: false
                                property var guidance: root.guidanceFor(modelData)
                                Layout.fillWidth: true
                                implicitHeight: guideLayout.implicitHeight + 28
                                radius: 16
                                color: root.surface
                                border.color: root.line

                                ColumnLayout {
                                    id: guideLayout
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 8

                                    Button {
                                        Layout.fillWidth: true
                                        text: symptomGuideCard.guidance.title
                                            + (symptomGuideCard.expanded ? "  ▴" : "  ▾")
                                        onClicked: symptomGuideCard.expanded = !symptomGuideCard.expanded
                                        contentItem: Label {
                                            text: parent.parent.text
                                            color: root.ink
                                            font.pixelSize: 14
                                            font.weight: Font.DemiBold
                                            wrapMode: Text.WordWrap
                                        }
                                        background: Rectangle {
                                            color: "transparent"
                                        }
                                    }

                                    Label {
                                        Layout.fillWidth: true
                                        text: symptomGuideCard.guidance.summary
                                        color: root.muted
                                        font.pixelSize: 12
                                        wrapMode: Text.WordWrap
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        visible: symptomGuideCard.expanded
                                        spacing: 7

                                        SectionLabel { text: "WHAT MAY HELP" }
                                        Repeater {
                                            model: symptomGuideCard.guidance.actions
                                            delegate: RowLayout {
                                                required property string modelData
                                                Layout.fillWidth: true
                                                spacing: 7
                                                Label {
                                                    text: "•"
                                                    color: root.rose
                                                    font.pixelSize: 13
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: modelData
                                                    color: root.ink
                                                    font.pixelSize: 12
                                                    wrapMode: Text.WordWrap
                                                }
                                            }
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: careContent.implicitHeight + 20
                                            radius: 12
                                            color: root.rosePale
                                            ColumnLayout {
                                                id: careContent
                                                anchors.fill: parent
                                                anchors.margins: 10
                                                spacing: 4
                                                Label {
                                                    text: "WHEN TO SEEK MEDICAL ADVICE"
                                                    color: root.roseDeep
                                                    font.pixelSize: 9
                                                    font.weight: Font.DemiBold
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: symptomGuideCard.guidance.seekCare
                                                    color: root.ink
                                                    font.pixelSize: 11
                                                    wrapMode: Text.WordWrap
                                                }
                                            }
                                        }

                                        SectionLabel { text: "SOURCES" }
                                        Repeater {
                                            model: symptomGuideCard.guidance.sources
                                            delegate: Button {
                                                required property var modelData
                                                Layout.fillWidth: true
                                                text: modelData.label
                                                onClicked: Qt.openUrlExternally(modelData.url)
                                                contentItem: Label {
                                                    text: parent.parent.text
                                                    color: root.roseDeep
                                                    font.pixelSize: 11
                                                    wrapMode: Text.WordWrap
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    StatusNote {
                        message: root.checkinMessage
                    }

                    StatusNote {
                        message: miora.statusMessage
                    }

                    Item { Layout.preferredHeight: 22 }
                }
            }

            ScrollView {
                id: insightsPage
                clip: true
                contentWidth: availableWidth
                ScrollBar.vertical.policy: ScrollBar.AsNeeded

                ColumnLayout {
                    width: insightsPage.availableWidth
                    spacing: 18

                    Item { Layout.preferredHeight: 2 }

                    PageHeading {
                        eyebrow: "INSIGHTS"
                        titleText: "Patterns, not guesses"
                        supportingText: "Your estimates become more useful as your personal history grows."
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        implicitHeight: insightCards.implicitHeight + 36
                        radius: 17
                        color: root.surface
                        border.color: root.line
                        border.width: 1

                        ColumnLayout {
                            id: insightCards
                            anchors.fill: parent
                            anchors.margins: 18
                            spacing: 14

                            RowLayout {
                                Layout.fillWidth: true
                                SectionLabel { text: "YOUR OVERVIEW" }
                            }

                            InsightRow {
                                label: "Recorded cycle intervals"
                                value: miora.dashboard.cyclesTracked || 0
                            }
                            Hairline {}
                            InsightRow {
                                label: "Average cycle length"
                                value: miora.dashboard.hasAverageCycleLength
                                    ? Math.round(miora.dashboard.averageCycleLength) + " days"
                                    : "Learning"
                            }
                            Hairline {}
                            InsightRow {
                                label: "Daily check-ins"
                                value: miora.dashboard.checkinsTracked || 0
                            }
                            Hairline {}
                            InsightRow {
                                label: "Current phase estimate"
                                value: miora.dashboard.phaseLabel || "Learning"
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        implicitHeight: privacyContent.implicitHeight + 36
                        radius: 17
                        color: root.sagePale

                        ColumnLayout {
                            id: privacyContent
                            anchors.fill: parent
                            anchors.margins: 18
                            spacing: 9

                            Label {
                                text: "PRIVATE BY DESIGN"
                                color: root.sage
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                font.letterSpacing: 1.3
                            }
                            Label {
                                Layout.fillWidth: true
                                text: "Your cycle records are stored locally in an SQLCipher-encrypted database. The database key is protected by Android Keystore."
                                color: root.ink
                                font.pixelSize: 13
                                lineHeight: 1.25
                                wrapMode: Text.WordWrap
                            }
                            Label {
                                Layout.fillWidth: true
                                text: "Encrypted export and restore run locally in the native application."
                                color: root.muted
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        visible: (miora.dashboard.symptomPatterns || []).length > 0
                        implicitHeight: symptomPatternContent.implicitHeight + 34
                        radius: 17
                        color: root.surface
                        border.color: root.line
                        border.width: 1
                        ColumnLayout {
                            id: symptomPatternContent
                            anchors.fill: parent
                            anchors.margins: 17
                            spacing: 9
                            SectionLabel {
                                text: "SYMPTOM PATTERNS · CYCLE DAY " + (miora.dashboard.phaseCycleDay || "")
                            }
                            Label {
                                Layout.fillWidth: true
                                text: "Estimated likelihood from saved check-ins. Only symptoms you have logged on this cycle day are shown."
                                color: root.muted
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                            }
                            Repeater {
                                model: miora.dashboard.symptomPatterns || []
                                delegate: InsightRow {
                                    required property var modelData
                                    label: modelData.label + " · " + modelData.observationsUsed + " check-ins"
                                    value: Math.round(modelData.probability * 100) + "%"
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        implicitHeight: recordedHistoryContent.implicitHeight + 34
                        radius: 17
                        color: root.surface
                        border.color: root.line
                        border.width: 1
                        ColumnLayout {
                            id: recordedHistoryContent
                            anchors.fill: parent
                            anchors.margins: 17
                            spacing: 8
                            SectionLabel { text: "RECORDED PERIOD STARTS" }
                            Label {
                                Layout.fillWidth: true
                                visible: (miora.dashboard.periodStarts || []).length === 0
                                text: "Your insights will take shape as you log period dates and daily check-ins."
                                color: root.muted
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                            }
                            Repeater {
                                model: root.reverseDates(miora.dashboard.periodStarts)
                                delegate: RowLayout {
                                    required property string modelData
                                    Layout.fillWidth: true
                                    spacing: 9
                                    Rectangle {
                                        width: 7
                                        height: 7
                                        radius: 4
                                        color: root.rose
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        text: modelData
                                        color: root.ink
                                        font.pixelSize: 12
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        implicitHeight: backupContent.implicitHeight + 36
                        radius: 17
                        color: root.surface
                        border.color: root.line
                        border.width: 1
                        ColumnLayout {
                            id: backupContent
                            anchors.fill: parent
                            anchors.margins: 17
                            spacing: 10

                            SectionLabel { text: "PRIVATE DATA RECOVERY" }
                            Label {
                                text: "Encrypted backup"
                                color: root.ink
                                font.pixelSize: 18
                                font.weight: Font.DemiBold
                            }
                            Label {
                                Layout.fillWidth: true
                                text: "Export your period history and check-ins into a portable encrypted backup. Choose a passphrase you can remember; Miora cannot recover it. AES-256-GCM with PBKDF2-SHA-256 key derivation."
                                color: root.muted
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                            }

                            SectionLabel { text: "CREATE BACKUP" }
                            TextField {
                                Layout.fillWidth: true
                                implicitHeight: 48
                                placeholderText: "New passphrase · at least 12 characters"
                                echoMode: TextInput.Password
                                text: root.exportPassphrase
                                onTextChanged: root.exportPassphrase = text
                            }
                            TextField {
                                Layout.fillWidth: true
                                implicitHeight: 48
                                placeholderText: "Confirm passphrase"
                                echoMode: TextInput.Password
                                text: root.exportPassphraseAgain
                                onTextChanged: root.exportPassphraseAgain = text
                            }
                            Button {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 48
                                text: "Create encrypted backup"
                                onClicked: root.createBackup()
                                contentItem: Label {
                                    text: parent.parent.text
                                    color: "#FFFFFF"
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: Rectangle {
                                    radius: 12
                                    color: root.rose
                                }
                            }
                            Label {
                                Layout.fillWidth: true
                                visible: root.encryptedBackupText.length > 0
                                text: "Copy the entire text, including its opening and closing braces. Store it in a password manager or separate file, not beside the passphrase."
                                color: root.muted
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                            }
                            TextArea {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 150
                                visible: root.encryptedBackupText.length > 0
                                readOnly: true
                                wrapMode: TextEdit.WrapAnywhere
                                text: root.encryptedBackupText
                                color: root.ink
                                background: Rectangle {
                                    radius: 12
                                    color: root.canvas
                                    border.color: root.line
                                }
                            }
                            Button {
                                Layout.fillWidth: true
                                visible: root.encryptedBackupText.length > 0
                                text: "Copy encrypted backup"
                                onClicked: miora.copyTextToClipboard(root.encryptedBackupText)
                            }

                            Hairline {}
                            SectionLabel { text: "RESTORE A BACKUP" }
                            TextArea {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 135
                                text: root.importPayload
                                onTextChanged: root.importPayload = text
                                placeholderText: "Paste the complete encrypted backup text here"
                                wrapMode: TextEdit.WrapAnywhere
                                color: root.ink
                                background: Rectangle {
                                    radius: 12
                                    color: root.canvas
                                    border.color: root.line
                                }
                            }
                            TextField {
                                Layout.fillWidth: true
                                implicitHeight: 48
                                placeholderText: "Backup passphrase"
                                echoMode: TextInput.Password
                                text: root.importPassphrase
                                onTextChanged: root.importPassphrase = text
                            }
                            Button {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 48
                                text: "Restore and replace current data"
                                onClicked: root.restoreBackup()
                                contentItem: Label {
                                    text: parent.parent.text
                                    color: "#FFFFFF"
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: Rectangle {
                                    radius: 12
                                    color: root.roseDeep
                                }
                            }
                            Label {
                                Layout.fillWidth: true
                                visible: root.backupError.length > 0
                                text: root.backupError
                                color: root.warning
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                            }
                            Label {
                                Layout.fillWidth: true
                                visible: root.backupStatus.length > 0
                                text: root.backupStatus
                                color: root.sage
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                            }
                        }
                    }

                    Button {
                        id: refreshInsightsButton
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        implicitHeight: 48
                        text: "Refresh insights"
                        onClicked: miora.refresh()
                        contentItem: Label {
                            text: refreshInsightsButton.text
                            color: root.roseDeep
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            radius: 14
                            color: root.rosePale
                        }
                    }

                    StatusNote {
                        message: miora.statusMessage
                    }

                    Item { Layout.preferredHeight: 22 }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 72
            color: root.surface
            border.color: root.line
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.topMargin: 7
                anchors.bottomMargin: 7
                spacing: 3

                Repeater {
                    model: [
                        { label: "Home", icon: "⌂" },
                        { label: "Calendar", icon: "▦" },
                        { label: "Check-in", icon: "＋" },
                        { label: "Insights", icon: "" }
                    ]

                    delegate: Item {
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 2
                            radius: 14
                            color: root.currentTab === index
                                ? root.rosePale : "transparent"
                        }

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 1

                            Item {
                                Layout.alignment: Qt.AlignHCenter
                                visible: index === 3
                                width: 20
                                height: 20

                                Row {
                                    anchors.bottom: parent.bottom
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    spacing: 2
                                    Repeater {
                                        model: [8, 14, 11]
                                        delegate: Rectangle {
                                            required property int modelData
                                            width: 4
                                            height: modelData
                                            radius: 1
                                            color: root.currentTab === 3
                                                ? root.roseDeep : root.muted
                                        }
                                    }
                                }
                            }
                            Label {
                                Layout.alignment: Qt.AlignHCenter
                                visible: index !== 3
                                text: modelData.icon
                                color: root.currentTab === index
                                    ? root.roseDeep : root.muted
                                font.pixelSize: 20
                                font.weight: Font.Medium
                            }
                            Label {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.label
                                color: root.currentTab === index
                                    ? root.roseDeep : root.muted
                                font.pixelSize: 10
                                font.weight: root.currentTab === index
                                    ? Font.DemiBold : Font.Medium
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.navigateTo(index)
                        }
                    }
                }
            }
        }
    }

    Connections {
        target: miora
        function onDashboardChanged() {
            if (root.currentTab === 2 && !root.checkinDirty)
                root.loadCheckin(true)
        }
    }

    onClosing: function(close) {
        miora.refresh()
    }

    Component.onCompleted: {
        miora.refresh()
        root.loadCheckin(true)
    }
}
