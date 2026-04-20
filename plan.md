ATLAS — Adaptive Traffic Light AI System

Flutter Web panel для настройки, менеджмента и контроля работы умной системы светофоров

Язык - Английский
Базовая локация - Куала Лумпур

Весь задний фон - Карта Google maps 3D/Google Maps 2D(разные варианты: спутник, flat и тд) с фильтром монитора от камер видео наблюдения и небольшой веньеткой

Главный функционал:
traffic light - светофор
hub - плата на участке дороге которая имеет одну или несколько камер и один или много светофоров
Каждые N секунд, камера делает фото, на фото накладывается цветной оверлей и отправляется ИИ. Должен вернуться ответ с [hub id, traffic light id[кол-во специальных машин(скорая, полиция, пожарные), кол-во обычных машин, кол-во грузовых машин.
Затем по формулам вычисляется какой светофор как следует переключить.
В Бд должны храниться состояния светофоров и хабов за последние 24часа(то есть очень старые должны очищаться).

Правая нижняя панель-окно(не вся левая часть экрана, а сворачиваемое и передвигаемое окно поверх карты) - изменение вида карты: переключение на 3D, 2D, Flat, спутник и тд. 

Правая верхняя панель-окно(не вся левая часть экрана, а сворачиваемое и передвигаемое окно поверх карты) - последние оповещения(заготовка под будущее)

Нижняя панель(тонкая чёрная полоска) - в левой части LAT LON ALT HOG, по центру дата и время, правая часть колво хабов, камер, светофоров.

Левая панель-окно(не вся левая часть экрана, а сворачиваемое и передвигаемое окно поверх карты) - список всех Hub’ов с плюсиком сверху чтобы добавить новый Hub. При нажатии на существующий Hub открывается окно с Последняя фотка от этого хаба, настройки хаба(ввести его Название(дефолтное просто Hub {ID}), Mac Address, Координаты, частота обновления. Добавление и настройка Traffic Lights, у каждого светофора есть ID (1,2,3,4,5 и тд и цвет) там же есть кнопка типо Сетап Traffic Lights и открывается последняя фотка от Hub, на которой ты рисуешь цветной overlay поверх дороги для каждого светофора чтобы ИИ понимал какой светофор за какой участок дороги отвечает. После сетапа этот оверлей сохраниться и будет накладываться на все фотки при отправке в ИИ

Симуляция светофоров:
В папке ATLAS/simulation
несколько хабов с заготовленными светофорами и фотками ATLAS/simulation/hub_{n}/image_{n}.png
у каждого хаба есть своя симуляция mac address
каждые N секунд (25)
хабы отправляют фото к ATLAS, а получают цвета для светофоров(зелёный/красный (жёлтый не нужен ведь по сути это переходник между красным и зелёным))

Будущие улучшения(пока не делать без команды):
Линк светофоров между собой для адаптивного флоу траффика.
Показ траффика подвижными партиклами.
Расширенная статистика
Оповещения и обозначение ненастроенных/выведенных из строя светофорах/хабах

Requerements:
Track 4: Green Horizon (Smart Cities & Mobility)
Background: Urban centers, particularly the Johor-Singapore Innovation Corridor, face severe mobility congestion. Achieving Net Zero emissions by 2050 requires a fundamental shift in how transport systems are managed and how carbon footprints are tracked.

Can I use non-Google AI tools?
Compulsory Tools: Google AI Studio and Antigravity are the official platforms recommended for building and coding assistance.
If you want to integrate AI it needs to be Gemini/Gemma and be built using the Google AI ecosystem stack (Gemini API, Vertex AI, Firebase Genkit, etc.).
Non-AI Tools: You are free to use any non-AI platforms or frameworks you prefer.

Technical Mandate: The "Build With AI" Requirement
To qualify for evaluation, every project must integrate the Google AI Ecosystem Stack as its core foundation. Solutions will be evaluated based on their transition from "Chat" (simple conversation) to "Action" (Autonomous Execution).
The Intelligence (Brain): Gemini (Flash for speed/low-latency or Pro for complex reasoning).
The Orchestrator: Vertex AI Agent Builder and Firebase Genkit for building Agentic AI workflows.
The Development Lifecycle: Google Cloud Workstations for coding and Google Cloud Run for serverless deployment.
The Context: Vertex AI Search for grounded Retrieval-Augmented Generation (RAG) using national or industrial datasets.

Mandatory Tools and Deployment:
To qualify every project is required to use Google AI Studio / Google Antigravity and must be deployed on Google Cloud Run.

Все API Key должны быть в .env