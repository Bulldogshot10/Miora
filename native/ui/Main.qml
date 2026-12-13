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
    property int symptomSeverity: 2
    property var selectedSymptoms: []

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
                                model: root.recentDates(miora.dashboard.periodStarts)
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
                                model: root.recentDates(miora.dashboard.checkinDates)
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
