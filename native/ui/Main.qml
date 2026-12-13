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
    Material.theme: Material.Light
    Material.primary: plum
    Material.accent: rose
    Material.background: canvas
    Material.foreground: ink

    readonly property color canvas: "#F7F3F0"
    readonly property color surface: "#FFFFFF"
    readonly property color surfaceSoft: "#F1E9ED"
    readonly property color ink: "#2B2229"
    readonly property color muted: "#786D76"
    readonly property color mutedSoft: "#A69AA2"
    readonly property color rose: "#A45D78"
    readonly property color roseDeep: "#82445E"
    readonly property color rosePale: "#F3E5EB"
    readonly property color plum: "#382A36"
    readonly property color plumSoft: "#4B3948"
    readonly property color sage: "#55745F"
    readonly property color sagePale: "#E8F0E9"
    readonly property color line: "#E9DFE4"
    readonly property color warning: "#A85E4F"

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
                            color: root.sage
                            font.pixelSize: 8
                            font.weight: Font.DemiBold
                            font.letterSpacing: 0.5
                        }
                    }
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
                        radius: 22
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
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        implicitHeight: forecastContent.implicitHeight + 34
                        radius: 19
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
                        radius: 20
                        color: root.surface
                        border.color: root.line
                        border.width: 1

                        ColumnLayout {
                            id: periodForm
                            anchors.fill: parent
                            anchors.margins: 18
                            spacing: 11

                            SectionLabel { text: "LOG A PERIOD" }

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
                                onClicked: miora.logPeriodStart(
                                    root.periodStartDate, root.periodEndDate)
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
                    spacing: 18

                    Item { Layout.preferredHeight: 2 }

                    PageHeading {
                        eyebrow: "CALENDAR"
                        titleText: "Your recorded dates"
                        supportingText: "A clear history makes your personal estimates more useful."
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        implicitHeight: periodsColumn.implicitHeight + 34
                        radius: 20
                        color: root.surface
                        border.color: root.line
                        border.width: 1

                        ColumnLayout {
                            id: periodsColumn
                            anchors.fill: parent
                            anchors.margins: 18
                            spacing: 11

                            RowLayout {
                                Layout.fillWidth: true
                                SectionLabel { text: "PERIOD STARTS" }
                                Item { Layout.fillWidth: true }
                                Label {
                                    text: String((miora.dashboard.periodStarts || []).length)
                                    color: root.muted
                                    font.pixelSize: 11
                                }
                            }

                            Label {
                                Layout.fillWidth: true
                                visible: !miora.dashboard.periodStarts
                                    || miora.dashboard.periodStarts.length === 0
                                text: "No period dates saved yet. Your history will appear here."
                                color: root.muted
                                font.pixelSize: 13
                                wrapMode: Text.WordWrap
                            }

                            Repeater {
                                model: miora.dashboard.periodStarts || []
                                delegate: Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 48
                                    radius: 12
                                    color: root.canvas

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 13
                                        anchors.rightMargin: 13
                                        spacing: 11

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
                                            font.pixelSize: 14
                                            font.weight: Font.Medium
                                        }
                                        Label {
                                            text: "PERIOD"
                                            color: root.roseDeep
                                            font.pixelSize: 8
                                            font.weight: Font.DemiBold
                                            font.letterSpacing: 0.7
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
                        color: root.surface
                        border.color: root.line
                        border.width: 1

                        ColumnLayout {
                            id: checkinsColumn
                            anchors.fill: parent
                            anchors.margins: 18
                            spacing: 11

                            RowLayout {
                                Layout.fillWidth: true
                                SectionLabel { text: "DAILY CHECK-INS" }
                                Item { Layout.fillWidth: true }
                                Label {
                                    text: String((miora.dashboard.checkinDates || []).length)
                                    color: root.muted
                                    font.pixelSize: 11
                                }
                            }

                            Label {
                                Layout.fillWidth: true
                                visible: !miora.dashboard.checkinDates
                                    || miora.dashboard.checkinDates.length === 0
                                text: "No daily check-ins saved yet."
                                color: root.muted
                                font.pixelSize: 13
                                wrapMode: Text.WordWrap
                            }

                            Repeater {
                                model: miora.dashboard.checkinDates || []
                                delegate: Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 48
                                    radius: 12
                                    color: root.canvas

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 13
                                        anchors.rightMargin: 13
                                        spacing: 11

                                        Rectangle {
                                            width: 7
                                            height: 7
                                            radius: 4
                                            color: root.sage
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            text: modelData
                                            color: root.ink
                                            font.pixelSize: 14
                                            font.weight: Font.Medium
                                        }
                                        Label {
                                            text: "CHECK-IN"
                                            color: root.sage
                                            font.pixelSize: 8
                                            font.weight: Font.DemiBold
                                            font.letterSpacing: 0.7
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Button {
                        id: refreshHistoryButton
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        implicitHeight: 48
                        text: "Refresh history"
                        onClicked: miora.refresh()
                        contentItem: Label {
                            text: refreshHistoryButton.text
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
                        radius: 20
                        color: root.surface
                        border.color: root.line
                        border.width: 1

                        ColumnLayout {
                            id: checkinForm
                            anchors.fill: parent
                            anchors.margins: 18
                            spacing: 13

                            SectionLabel { text: "CHECK-IN DATE" }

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
                                onAccepted: root.loadCheckin()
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
                                    text: Math.round(root.moodScore) + " / 5"
                                    color: root.roseDeep
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                            }

                            Slider {
                                id: moodSlider
                                Layout.fillWidth: true
                                implicitHeight: 32
                                from: 1
                                to: 5
                                stepSize: 1
                                value: root.moodScore
                                onMoved: root.moodScore = value
                                background: Rectangle {
                                    x: moodSlider.leftPadding
                                    y: moodSlider.topPadding + moodSlider.availableHeight / 2 - height / 2
                                    width: moodSlider.availableWidth
                                    height: 4
                                    radius: 2
                                    color: root.line
                                    Rectangle {
                                        width: moodSlider.visualPosition * parent.width
                                        height: parent.height
                                        radius: 2
                                        color: root.rose
                                    }
                                }
                                handle: Rectangle {
                                    x: moodSlider.leftPadding
                                        + moodSlider.visualPosition
                                        * (moodSlider.availableWidth - width)
                                    y: moodSlider.topPadding
                                        + moodSlider.availableHeight / 2 - height / 2
                                    width: 20
                                    height: 20
                                    radius: 10
                                    color: root.rose
                                    border.color: "#FFFFFF"
                                    border.width: 3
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
                                onMoved: root.energyScore = value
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
                                    text: "Drained"
                                    color: root.muted
                                    font.pixelSize: 10
                                }
                                Item { Layout.fillWidth: true }
                                Label {
                                    text: "Energized"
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
                                rowSpacing: 2
                                columnSpacing: 8

                                CheckBox {
                                    id: crampsBox
                                    text: "Cramps"
                                    checked: root.selectedSymptoms.indexOf("cramps") >= 0
                                    onToggled: root.toggleSymptom("cramps", checked)
                                    implicitHeight: 48
                                    indicator: Rectangle {
                                        implicitWidth: 21
                                        implicitHeight: 21
                                        x: crampsBox.leftPadding
                                        y: crampsBox.height / 2 - height / 2
                                        radius: 6
                                        color: crampsBox.checked ? root.rose : root.surface
                                        border.color: crampsBox.checked ? root.rose : root.mutedSoft
                                        border.width: 1
                                        Label {
                                            anchors.centerIn: parent
                                            visible: crampsBox.checked
                                            text: "✓"
                                            color: "#FFFFFF"
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                        }
                                    }
                                    contentItem: Label {
                                        text: crampsBox.text
                                        color: root.ink
                                        font.pixelSize: 13
                                        verticalAlignment: Text.AlignVCenter
                                        leftPadding: crampsBox.indicator.width + crampsBox.spacing
                                    }
                                }
                                CheckBox {
                                    id: bloatingBox
                                    text: "Bloating"
                                    checked: root.selectedSymptoms.indexOf("bloating") >= 0
                                    onToggled: root.toggleSymptom("bloating", checked)
                                    implicitHeight: 48
                                    indicator: Rectangle {
                                        implicitWidth: 21
                                        implicitHeight: 21
                                        x: bloatingBox.leftPadding
                                        y: bloatingBox.height / 2 - height / 2
                                        radius: 6
                                        color: bloatingBox.checked ? root.rose : root.surface
                                        border.color: bloatingBox.checked ? root.rose : root.mutedSoft
                                        border.width: 1
                                        Label {
                                            anchors.centerIn: parent
                                            visible: bloatingBox.checked
                                            text: "✓"
                                            color: "#FFFFFF"
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                        }
                                    }
                                    contentItem: Label {
                                        text: bloatingBox.text
                                        color: root.ink
                                        font.pixelSize: 13
                                        verticalAlignment: Text.AlignVCenter
                                        leftPadding: bloatingBox.indicator.width + bloatingBox.spacing
                                    }
                                }
                                CheckBox {
                                    id: headacheBox
                                    text: "Headache"
                                    checked: root.selectedSymptoms.indexOf("headache") >= 0
                                    onToggled: root.toggleSymptom("headache", checked)
                                    implicitHeight: 48
                                    indicator: Rectangle {
                                        implicitWidth: 21
                                        implicitHeight: 21
                                        x: headacheBox.leftPadding
                                        y: headacheBox.height / 2 - height / 2
                                        radius: 6
                                        color: headacheBox.checked ? root.rose : root.surface
                                        border.color: headacheBox.checked ? root.rose : root.mutedSoft
                                        border.width: 1
                                        Label {
                                            anchors.centerIn: parent
                                            visible: headacheBox.checked
                                            text: "✓"
                                            color: "#FFFFFF"
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                        }
                                    }
                                    contentItem: Label {
                                        text: headacheBox.text
                                        color: root.ink
                                        font.pixelSize: 13
                                        verticalAlignment: Text.AlignVCenter
                                        leftPadding: headacheBox.indicator.width + headacheBox.spacing
                                    }
                                }
                                CheckBox {
                                    id: fatigueBox
                                    text: "Fatigue"
                                    checked: root.selectedSymptoms.indexOf("fatigue") >= 0
                                    onToggled: root.toggleSymptom("fatigue", checked)
                                    implicitHeight: 48
                                    indicator: Rectangle {
                                        implicitWidth: 21
                                        implicitHeight: 21
                                        x: fatigueBox.leftPadding
                                        y: fatigueBox.height / 2 - height / 2
                                        radius: 6
                                        color: fatigueBox.checked ? root.rose : root.surface
                                        border.color: fatigueBox.checked ? root.rose : root.mutedSoft
                                        border.width: 1
                                        Label {
                                            anchors.centerIn: parent
                                            visible: fatigueBox.checked
                                            text: "✓"
                                            color: "#FFFFFF"
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                        }
                                    }
                                    contentItem: Label {
                                        text: fatigueBox.text
                                        color: root.ink
                                        font.pixelSize: 13
                                        verticalAlignment: Text.AlignVCenter
                                        leftPadding: fatigueBox.indicator.width + fatigueBox.spacing
                                    }
                                }
                                CheckBox {
                                    id: moodChangesBox
                                    text: "Mood changes"
                                    checked: root.selectedSymptoms.indexOf("mood_changes") >= 0
                                    onToggled: root.toggleSymptom("mood_changes", checked)
                                    implicitHeight: 48
                                    indicator: Rectangle {
                                        implicitWidth: 21
                                        implicitHeight: 21
                                        x: moodChangesBox.leftPadding
                                        y: moodChangesBox.height / 2 - height / 2
                                        radius: 6
                                        color: moodChangesBox.checked ? root.rose : root.surface
                                        border.color: moodChangesBox.checked ? root.rose : root.mutedSoft
                                        border.width: 1
                                        Label {
                                            anchors.centerIn: parent
                                            visible: moodChangesBox.checked
                                            text: "✓"
                                            color: "#FFFFFF"
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                        }
                                    }
                                    contentItem: Label {
                                        text: moodChangesBox.text
                                        color: root.ink
                                        font.pixelSize: 13
                                        verticalAlignment: Text.AlignVCenter
                                        leftPadding: moodChangesBox.indicator.width + moodChangesBox.spacing
                                    }
                                }
                            }

                            Hairline {}

                            Label {
                                text: "Symptom severity"
                                color: root.ink
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                            }

                            ComboBox {
                                id: severityCombo
                                Layout.fillWidth: true
                                implicitHeight: 50
                                model: ["Mild", "Moderate", "Severe"]
                                currentIndex: root.symptomSeverity - 1
                                onActivated: root.symptomSeverity = currentIndex + 1
                                contentItem: Label {
                                    leftPadding: 13
                                    text: severityCombo.displayText
                                    color: root.ink
                                    font.pixelSize: 14
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: Rectangle {
                                    radius: 12
                                    color: root.canvas
                                    border.color: severityCombo.activeFocus
                                        ? root.rose : root.line
                                    border.width: severityCombo.activeFocus ? 2 : 1
                                }
                            }

                            Button {
                                id: saveCheckinButton
                                Layout.fillWidth: true
                                implicitHeight: 50
                                text: "Save check-in"
                                onClicked: miora.saveDailyCheckin(
                                    root.checkinDate,
                                    Math.round(root.moodScore),
                                    Math.round(root.energyScore),
                                    root.symptomEntries())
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
                        }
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
                        radius: 20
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
                        radius: 20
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
                                text: "Encrypted export and restore are being connected to the native app layer."
                                color: root.muted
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
                            onClicked: {
                                root.currentTab = index
                                if (index === 2)
                                    root.loadCheckin()
                            }
                        }
                    }
                }
            }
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
