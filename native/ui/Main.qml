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
    color: "#17121a"

    Material.theme: Material.Dark
    Material.accent: "#d48ca6"

    property int currentTab: 0
    property string periodStartDate: miora.todayIsoDate()
    property string periodEndDate: ""
    property string checkinDate: miora.todayIsoDate()
    property real moodScore: 3
    property real energyScore: 3
    property int symptomSeverity: 2
    property var selectedSymptoms: []

    function toggleSymptom(code, checked) {
        const next = selectedSymptoms.slice()
        const index = next.indexOf(code)
        if (checked && index < 0)
            next.push(code)
        else if (!checked && index >= 0)
            next.splice(index, 1)
        selectedSymptoms = next
    }

    function symptomEntries() {
        return selectedSymptoms.map(function(code) {
            return { code: code, severity: symptomSeverity }
        })
    }

    function loadCheckin() {
        const record = miora.loadDailyCheckin(checkinDate)
        moodScore = record.found ? record.moodScore : 3
        energyScore = record.found ? record.energyScore : 3
        selectedSymptoms = record.found
            ? record.symptoms.map(function(item) { return item.code })
            : []
    }

    header: ToolBar {
        height: 66
        background: Rectangle { color: "#201923" }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 22
            anchors.rightMargin: 20
            spacing: 10

            ColumnLayout {
                spacing: 0
                Label {
                    text: "miora"
                    color: "#f3dce5"
                    font.pixelSize: 24
                    font.weight: Font.DemiBold
                }
                Label {
                    text: "understand your rhythm"
                    color: "#b9a8b5"
                    font.pixelSize: 10
                    font.letterSpacing: 1.1
                }
            }

            Item { Layout.fillWidth: true }

            Rectangle {
                width: 9
                height: 9
                radius: 5
                color: miora.ready ? "#82c6a3" : "#d48ca6"
            }
        }
    }

    footer: TabBar {
        id: navigation
        currentIndex: root.currentTab
        onCurrentIndexChanged: root.currentTab = currentIndex

        background: Rectangle {
            color: "#211923"
            border.color: "#382b38"
            border.width: 1
        }

        TabButton { text: "Home" }
        TabButton { text: "Calendar" }
        TabButton { text: "Check-in" }
        TabButton { text: "Insights" }
    }

    StackLayout {
        anchors.fill: parent
        currentIndex: root.currentTab

        ScrollView {
            id: homeView
            clip: true
            contentWidth: availableWidth

            ColumnLayout {
                width: homeView.availableWidth
                spacing: 16

                Item { Layout.preferredHeight: 2 }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 20
                    Layout.rightMargin: 20
                    spacing: 4

                    Label {
                        text: "YOUR CYCLE"
                        color: "#c89bad"
                        font.pixelSize: 11
                        font.letterSpacing: 1.5
                    }
                    Label {
                        text: miora.dashboard.hasPeriod
                            ? "Cycle day " + miora.dashboard.cycleDay
                            : "Start with one period date"
                        color: "#f4eaf0"
                        font.pixelSize: 28
                        font.weight: Font.Medium
                        wrapMode: Text.WordWrap
                    }
                    Label {
                        text: miora.dashboard.phaseLabel || "Still learning your cycle"
                        color: "#c9b9c7"
                        font.pixelSize: 14
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 16
                    Layout.rightMargin: 16
                    implicitHeight: phaseContent.implicitHeight + 36
                    radius: 22
                    color: "#302331"
                    border.color: "#59404f"
                    border.width: 1

                    ColumnLayout {
                        id: phaseContent
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                text: "CURRENT PHASE"
                                color: "#d7aabe"
                                font.pixelSize: 10
                                font.letterSpacing: 1.3
                            }
                            Item { Layout.fillWidth: true }
                            Label {
                                visible: miora.dashboard.isPersonalizedPhase === true
                                text: "PERSONALIZED"
                                color: "#e8bdd0"
                                font.pixelSize: 9
                                font.letterSpacing: 0.8
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            text: miora.dashboard.phaseLabel || "Learning your pattern"
                            color: "#fff1f6"
                            font.pixelSize: 22
                            font.weight: Font.DemiBold
                            wrapMode: Text.WordWrap
                        }
                        Label {
                            Layout.fillWidth: true
                            text: miora.dashboard.phaseDescription || ""
                            color: "#d0c0cb"
                            font.pixelSize: 13
                            wrapMode: Text.WordWrap
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 16
                    Layout.rightMargin: 16
                    implicitHeight: predictionContent.implicitHeight + 36
                    radius: 22
                    color: "#28202b"
                    border.color: "#463543"
                    border.width: 1

                    ColumnLayout {
                        id: predictionContent
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 8

                        Label {
                            text: "NEXT PERIOD WINDOW"
                            color: "#c89bad"
                            font.pixelSize: 10
                            font.letterSpacing: 1.3
                        }
                        Label {
                            Layout.fillWidth: true
                            text: miora.dashboard.hasPrediction
                                ? miora.dashboard.expectedNextPeriodStart
                                : "Not enough cycle history yet"
                            color: "#fff1f6"
                            font.pixelSize: 24
                            font.weight: Font.DemiBold
                            wrapMode: Text.WordWrap
                        }
                        Label {
                            visible: miora.dashboard.hasPrediction === true
                            text: "Estimated window: " + miora.dashboard.earliestNextPeriodStart
                                  + " to " + miora.dashboard.latestNextPeriodStart
                            color: "#cdbdc9"
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                        }
                        Label {
                            visible: miora.dashboard.hasPrediction !== true
                            text: "Log a few period starts to build a personal forecast."
                            color: "#cdbdc9"
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 16
                    Layout.rightMargin: 16
                    implicitHeight: statsContent.implicitHeight + 32
                    radius: 22
                    color: "#28202b"

                    ColumnLayout {
                        id: statsContent
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 12

                        Label {
                            text: "YOUR TRACKING"
                            color: "#c89bad"
                            font.pixelSize: 10
                            font.letterSpacing: 1.3
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            StatTile {
                                Layout.fillWidth: true
                                value: miora.dashboard.cyclesTracked || 0
                                label: "cycles logged"
                            }
                            StatTile {
                                Layout.fillWidth: true
                                value: miora.dashboard.checkinsTracked || 0
                                label: "daily check-ins"
                            }
                            StatTile {
                                Layout.fillWidth: true
                                value: miora.dashboard.hasAverageCycleLength
                                    ? Math.round(miora.dashboard.averageCycleLength) + "d"
                                    : "—"
                                label: "average cycle"
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 16
                    Layout.rightMargin: 16
                    implicitHeight: periodForm.implicitHeight + 36
                    radius: 22
                    color: "#28202b"

                    ColumnLayout {
                        id: periodForm
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 10

                        Label {
                            text: "LOG A PERIOD"
                            color: "#c89bad"
                            font.pixelSize: 10
                            font.letterSpacing: 1.3
                        }
                        TextField {
                            Layout.fillWidth: true
                            text: root.periodStartDate
                            placeholderText: "Start date · YYYY-MM-DD"
                            onTextChanged: root.periodStartDate = text
                        }
                        TextField {
                            Layout.fillWidth: true
                            text: root.periodEndDate
                            placeholderText: "Last bleeding day (optional)"
                            onTextChanged: root.periodEndDate = text
                        }
                        Button {
                            Layout.fillWidth: true
                            text: "Save period"
                            onClicked: miora.logPeriodStart(root.periodStartDate, root.periodEndDate)
                        }
                    }
                }

                Label {
                    Layout.fillWidth: true
                    Layout.leftMargin: 20
                    Layout.rightMargin: 20
                    text: miora.statusMessage
                    color: "#cdbdc9"
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                }

                Item { Layout.preferredHeight: 18 }
            }
        }

        ScrollView {
            id: calendarView
            clip: true
            contentWidth: availableWidth

            ColumnLayout {
                width: calendarView.availableWidth
                spacing: 14

                Item { Layout.preferredHeight: 2 }
                ColumnLayout {
                    Layout.leftMargin: 20
                    Layout.rightMargin: 20
                    spacing: 4
                    Label {
                        text: "CALENDAR"
                        color: "#c89bad"
                        font.pixelSize: 11
                        font.letterSpacing: 1.5
                    }
                    Label {
                        text: "Your recorded dates"
                        color: "#f4eaf0"
                        font.pixelSize: 26
                        font.weight: Font.Medium
                    }
                    Label {
                        text: "A clear history makes your personal estimates more useful."
                        color: "#b9a8b5"
                        font.pixelSize: 13
                        wrapMode: Text.WordWrap
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 16
                    Layout.rightMargin: 16
                    implicitHeight: periodsColumn.implicitHeight + 34
                    radius: 20
                    color: "#28202b"

                    ColumnLayout {
                        id: periodsColumn
                        anchors.fill: parent
                        anchors.margins: 17
                        spacing: 10
                        Label {
                            text: "PERIOD STARTS"
                            color: "#d7aabe"
                            font.pixelSize: 10
                            font.letterSpacing: 1.2
                        }
                        Label {
                            visible: !miora.dashboard.periodStarts || miora.dashboard.periodStarts.length === 0
                            text: "No period dates saved yet."
                            color: "#cdbdc9"
                            font.pixelSize: 13
                        }
                        Repeater {
                            model: miora.dashboard.periodStarts || []
                            delegate: Rectangle {
                                Layout.fillWidth: true
                                height: 42
                                radius: 10
                                color: "#352a37"
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    Label {
                                        text: "●"
                                        color: "#d48ca6"
                                        font.pixelSize: 10
                                    }
                                    Label {
                                        text: modelData
                                        color: "#f1e4ec"
                                        font.pixelSize: 14
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 16
                    Layout.rightMargin: 16
                    implicitHeight: checkinsColumn.implicitHeight + 34
                    radius: 20
                    color: "#28202b"

                    ColumnLayout {
                        id: checkinsColumn
                        anchors.fill: parent
                        anchors.margins: 17
                        spacing: 10
                        Label {
                            text: "DAILY CHECK-INS"
                            color: "#d7aabe"
                            font.pixelSize: 10
                            font.letterSpacing: 1.2
                        }
                        Label {
                            visible: !miora.dashboard.checkinDates || miora.dashboard.checkinDates.length === 0
                            text: "No daily check-ins saved yet."
                            color: "#cdbdc9"
                            font.pixelSize: 13
                        }
                        Repeater {
                            model: miora.dashboard.checkinDates || []
                            delegate: Rectangle {
                                Layout.fillWidth: true
                                height: 42
                                radius: 10
                                color: "#352a37"
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    Label {
                                        text: "◦"
                                        color: "#bd9fb1"
                                        font.pixelSize: 17
                                    }
                                    Label {
                                        text: modelData
                                        color: "#f1e4ec"
                                        font.pixelSize: 14
                                    }
                                }
                            }
                        }
                    }
                }

                Button {
                    Layout.fillWidth: true
                    Layout.leftMargin: 16
                    Layout.rightMargin: 16
                    text: "Refresh history"
                    onClicked: miora.refresh()
                }
                Item { Layout.preferredHeight: 18 }
            }
        }

        ScrollView {
            id: checkinView
            clip: true
            contentWidth: availableWidth

            ColumnLayout {
                width: checkinView.availableWidth
                spacing: 14

                Item { Layout.preferredHeight: 2 }
                ColumnLayout {
                    Layout.leftMargin: 20
                    Layout.rightMargin: 20
                    spacing: 4
                    Label {
                        text: "DAILY CHECK-IN"
                        color: "#c89bad"
                        font.pixelSize: 11
                        font.letterSpacing: 1.5
                    }
                    Label {
                        text: "How are you today?"
                        color: "#f4eaf0"
                        font.pixelSize: 26
                        font.weight: Font.Medium
                    }
                    Label {
                        text: "Your notes stay on this device."
                        color: "#b9a8b5"
                        font.pixelSize: 13
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 16
                    Layout.rightMargin: 16
                    implicitHeight: checkinForm.implicitHeight + 36
                    radius: 20
                    color: "#28202b"

                    ColumnLayout {
                        id: checkinForm
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 14

                        TextField {
                            Layout.fillWidth: true
                            text: root.checkinDate
                            placeholderText: "Date · YYYY-MM-DD"
                            onTextChanged: root.checkinDate = text
                            onAccepted: root.loadCheckin()
                        }

                        Label {
                            text: "Mood · " + Math.round(root.moodScore) + " / 5"
                            color: "#e9dbe4"
                            font.pixelSize: 15
                        }
                        Slider {
                            id: moodSlider
                            Layout.fillWidth: true
                            from: 1
                            to: 5
                            stepSize: 1
                            value: root.moodScore
                            onMoved: root.moodScore = value
                        }

                        Label {
                            text: "Energy · " + Math.round(root.energyScore) + " / 5"
                            color: "#e9dbe4"
                            font.pixelSize: 15
                        }
                        Slider {
                            id: energySlider
                            Layout.fillWidth: true
                            from: 1
                            to: 5
                            stepSize: 1
                            value: root.energyScore
                            onMoved: root.energyScore = value
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 1
                            color: "#493846"
                        }

                        Label {
                            text: "Symptoms"
                            color: "#f4eaf0"
                            font.pixelSize: 17
                            font.weight: Font.Medium
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            rowSpacing: 2
                            columnSpacing: 8

                            CheckBox {
                                text: "Cramps"
                                checked: root.selectedSymptoms.indexOf("cramps") >= 0
                                onToggled: root.toggleSymptom("cramps", checked)
                            }
                            CheckBox {
                                text: "Bloating"
                                checked: root.selectedSymptoms.indexOf("bloating") >= 0
                                onToggled: root.toggleSymptom("bloating", checked)
                            }
                            CheckBox {
                                text: "Headache"
                                checked: root.selectedSymptoms.indexOf("headache") >= 0
                                onToggled: root.toggleSymptom("headache", checked)
                            }
                            CheckBox {
                                text: "Fatigue"
                                checked: root.selectedSymptoms.indexOf("fatigue") >= 0
                                onToggled: root.toggleSymptom("fatigue", checked)
                            }
                            CheckBox {
                                text: "Mood changes"
                                checked: root.selectedSymptoms.indexOf("mood_changes") >= 0
                                onToggled: root.toggleSymptom("mood_changes", checked)
                            }
                        }

                        Label {
                            text: "Symptom severity"
                            color: "#e9dbe4"
                            font.pixelSize: 14
                        }
                        ComboBox {
                            Layout.fillWidth: true
                            model: ["Mild", "Moderate", "Severe"]
                            currentIndex: root.symptomSeverity - 1
                            onActivated: root.symptomSeverity = currentIndex + 1
                        }

                        Button {
                            Layout.fillWidth: true
                            text: "Save check-in"
                            onClicked: miora.saveDailyCheckin(
                                root.checkinDate,
                                Math.round(root.moodScore),
                                Math.round(root.energyScore),
                                root.symptomEntries())
                        }
                        Button {
                            Layout.fillWidth: true
                            flat: true
                            text: "Load saved check-in"
                            onClicked: root.loadCheckin()
                        }
                    }
                }

                Label {
                    Layout.leftMargin: 20
                    Layout.rightMargin: 20
                    Layout.fillWidth: true
                    text: miora.statusMessage
                    color: "#cdbdc9"
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                }
                Item { Layout.preferredHeight: 18 }
            }
        }

        ScrollView {
            id: insightsView
            clip: true
            contentWidth: availableWidth

            ColumnLayout {
                width: insightsView.availableWidth
                spacing: 14

                Item { Layout.preferredHeight: 2 }
                ColumnLayout {
                    Layout.leftMargin: 20
                    Layout.rightMargin: 20
                    spacing: 4
                    Label {
                        text: "INSIGHTS"
                        color: "#c89bad"
                        font.pixelSize: 11
                        font.letterSpacing: 1.5
                    }
                    Label {
                        text: "Patterns, not guesses"
                        color: "#f4eaf0"
                        font.pixelSize: 26
                        font.weight: Font.Medium
                    }
                    Label {
                        text: "Your estimates improve as your personal history grows."
                        color: "#b9a8b5"
                        font.pixelSize: 13
                        wrapMode: Text.WordWrap
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 16
                    Layout.rightMargin: 16
                    implicitHeight: insightCards.implicitHeight + 34
                    radius: 20
                    color: "#28202b"

                    ColumnLayout {
                        id: insightCards
                        anchors.fill: parent
                        anchors.margins: 17
                        spacing: 14

                        InsightRow {
                            label: "Recorded cycle intervals"
                            value: miora.dashboard.cyclesTracked || 0
                        }
                        InsightRow {
                            label: "Average cycle length"
                            value: miora.dashboard.hasAverageCycleLength
                                ? Math.round(miora.dashboard.averageCycleLength) + " days"
                                : "Learning"
                        }
                        InsightRow {
                            label: "Daily check-ins"
                            value: miora.dashboard.checkinsTracked || 0
                        }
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
                    implicitHeight: privacyContent.implicitHeight + 34
                    radius: 20
                    color: "#302331"
                    border.color: "#59404f"
                    border.width: 1

                    ColumnLayout {
                        id: privacyContent
                        anchors.fill: parent
                        anchors.margins: 17
                        spacing: 8

                        Label {
                            text: "PRIVATE BY DESIGN"
                            color: "#d7aabe"
                            font.pixelSize: 10
                            font.letterSpacing: 1.2
                        }
                        Label {
                            Layout.fillWidth: true
                            text: "Your cycle records are stored locally in an SQLCipher-encrypted database. The database key is protected by Android Keystore."
                            color: "#eee1e9"
                            font.pixelSize: 13
                            wrapMode: Text.WordWrap
                        }
                        Label {
                            Layout.fillWidth: true
                            text: "Encrypted export and restore are being connected to the native app layer."
                            color: "#c5b4c0"
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                        }
                    }
                }

                Button {
                    Layout.fillWidth: true
                    Layout.leftMargin: 16
                    Layout.rightMargin: 16
                    text: "Refresh insights"
                    onClicked: miora.refresh()
                }
                Item { Layout.preferredHeight: 18 }
            }
        }
    }

    component StatTile: Rectangle {
        required property var value
        required property string label
        implicitHeight: 82
        radius: 14
        color: "#392b3b"

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 10
            spacing: 3
            Label {
                Layout.fillWidth: true
                text: parent.parent.value
                color: "#fff0f6"
                font.pixelSize: 20
                font.weight: Font.DemiBold
                horizontalAlignment: Text.AlignHCenter
            }
            Label {
                Layout.fillWidth: true
                text: parent.parent.label
                color: "#cbb9c7"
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
        spacing: 8
        Label {
            Layout.fillWidth: true
            text: parent.label
            color: "#cdbdc9"
            font.pixelSize: 13
            wrapMode: Text.WordWrap
        }
        Label {
            text: parent.value
            color: "#f3e7ef"
            font.pixelSize: 14
            font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignRight
        }
    }

    onClosing: function(close) {
        miora.refresh()
    }

    Component.onCompleted: {
        miora.refresh()
        root.loadCheckin()
    }
}
